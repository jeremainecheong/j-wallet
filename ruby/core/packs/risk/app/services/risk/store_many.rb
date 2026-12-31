# frozen_string_literal: true

module Risk
  # Reads what Store does, for many wallet payments in the same few queries.
  # Every join is a lookup join by hand, so that a small table is never read
  # whole: that would wait for rows other payments are writing.
  class StoreMany < Store
    BULK = Jwallet::Shared::Bulk
    SUBJECTS_SQL = <<~SQL
      SELECT v.c0 AS n, o.amount, o.currency, o.merchant_id, w.owner_id AS buyer_id, b.created_at AS account_opened_at,
             m.created_at AS shop_opened_at, s.strictness, s.guest_limit, t.id AS sale_id
        FROM %s
       INNER LOOKUP JOIN orders.orders AS o ON o.id = v.c1
        LEFT LOOKUP JOIN wallet.wallets AS w ON w.id = v.c2
        LEFT LOOKUP JOIN identity.buyer_accounts AS b ON b.buyer_id = w.owner_id
        LEFT LOOKUP JOIN onboarding.merchants AS m ON m.id = o.merchant_id
        LEFT LOOKUP JOIN risk.shop_settings AS s ON s.merchant_id = o.merchant_id
        LEFT LOOKUP JOIN orders.till_sales AS t ON t.order_id = o.id
    SQL
    # There may be fifty rows for each payment, so they hold only what the rules about paying from a wallet ask for,
    # and a number in place of the id they were found by.
    HISTORY_COLUMNS = { counterparty_id: "NULL::UUID", card_key: "NULL::STRING", device_key: "NULL::STRING", sale_id: "NULL::UUID",
                        seconds: "extract(epoch FROM created_at)::FLOAT8" }.freeze
    HISTORY_SQL = <<~SQL
      SELECT n, %<columns>s
        FROM (SELECT v.c0 AS n, a.*, row_number() OVER (PARTITION BY v.c0 ORDER BY a.created_at DESC) AS place
                FROM %<keys>s
                INNER LOOKUP JOIN risk.assessments AS a
                      ON a.%<column>s = v.c1::%<type>s AND a.created_at > now() - INTERVAL '%<seconds>d seconds')
       WHERE place <= %<limit>s
    SQL
    DECLINED_SQL = <<~SQL
      SELECT DISTINCT r.subject FROM %s INNER LOOKUP JOIN risk.reviews AS r ON r.subject = v.c0
       WHERE r.status = 'DECLINED' AND r.decided_at > now() - INTERVAL '30 days'
    SQL
    TYPES = { buyer_id: "UUID", device_key: "STRING" }.freeze
    private_constant :SUBJECTS_SQL, :HISTORY_COLUMNS, :HISTORY_SQL, :DECLINED_SQL, :TYPES

    # What Store gives for one, for each request in order: [facts, history],
    # or nil where what it names does not exist.
    def about(requests)
      rows = subjects(requests)
      return requests.map { nil } if rows.empty?

      attempts = requests.each_with_index.map { |request, n| attempt(request, rows[n]) }
      people = People.new(@db, attempts.compact)
      windows = windows(attempts.compact)
      found = BULK.read(@db, **people.readings, **windows.to_h { |window, keys| [window.part, looking_up(window, keys)] })
      people.found(found)
      attempts.each_with_index.map do |attempt, n|
        attempt && [Facts.new(attempt:, picture: picture(people.about(attempt).merge(rows[n]))), past(attempt, found)]
      end
    end

    # What is known about the people and the lists, by who they are.
    class People
      def initialize(db, attempts)
        @db = db
        @attempts = attempts
      end

      def readings
        subjects = BULK.rows_sql(@db, ["STRING"], @attempts.map(&:subject).uniq.zip)
        values = @attempts.flat_map { values(it) }
        { devices: rows("d.*", "risk.devices AS d ON d.buyer_id = v.c0", "UUID", @attempts.filter_map(&:buyer_id)),
          entries: rows("e.*", "risk.entries AS e ON e.value = v.c0 AND e.removed_at IS NULL", "STRING", values),
          declined: BULK::Reading.of(format(DECLINED_SQL, subjects)) }
      end

      def found(results)
        @devices = results[:devices].group_by { it[:buyer_id] }
        @entries = results[:entries].group_by { it[:value] }
        @declined = results[:declined].to_set { it[:subject] }
      end

      def about(attempt)
        seen = @devices.fetch(attempt.buyer_id, [])
        { device_seen_at: seen.find { it[:device_key] == attempt.device_key }&.fetch(:first_seen_at),
          first_device_at: seen.map { it[:first_seen_at] }.min, declined_before: @declined.include?(attempt.subject),
          entries: values(attempt).flat_map { @entries.fetch(it, []) }
                                  .select { it[:merchant_id].nil? || it[:merchant_id] == attempt.merchant_id }
                                  .map { it.slice(:kind, :value, :treatment).transform_keys(&:to_s) } }
      end

      private

      def values(attempt) = attempt.to_h.values_at(:buyer_id, :merchant_id, :address_key, :device_key).compact

      def rows(columns, join, type, keys)
        return BULK::Reading.of(nil) if keys.empty?

        BULK::Reading.of("SELECT #{columns} FROM #{BULK.rows_sql(@db, [type], keys.uniq.zip)} INNER LOOKUP JOIN #{join}")
      end
    end
    private_constant :People

    private

    # {place in requests => row}
    def subjects(requests)
      asked = requests.each_with_index.filter_map do |request, n|
        ids = request.values_at(:order_id, :from_wallet_id)
        [n, *ids] if ids.all? { Jwallet::Shared::Ids.uuid?(it) }
      end
      found = BULK::Reading.of(asked.any? ? format(SUBJECTS_SQL, BULK.rows_sql(@db, %w[INT8 UUID UUID], asked)) : nil)
      BULK.read(@db, found:).fetch(:found).to_h { [it[:n], it] }
    end

    def attempt(request, row)
      return unless row

      Attempt.build(**request.except(:from_wallet_id), **row.slice(:amount, :currency, :buyer_id, :merchant_id, :sale_id))
    end

    # {window => the keys to look up in it}
    def windows(attempts)
      attempts.flat_map { Windows.for(it) }.uniq { |window, key| [window.part, key] }
              .group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
    end

    # { part => [Past] } of one attempt, newest first.
    def past(attempt, found)
      Windows.for(attempt).to_h { |window, key| [window.part, found.fetch(window.part).fetch(key, [])] }
    end

    # Gives {key looked up => [Past]}, at most the window's limit for each.
    def looking_up(window, keys)
      sql = format(HISTORY_SQL, column: window.column, type: TYPES.fetch(window.column), limit: window.limit,
                                seconds: window.seconds, columns: columns(window),
                                keys: BULK.rows_sql(@db, %w[INT8 STRING], keys.each_with_index.map { |key, n| [n, key] }))
      BULK::Reading.of(sql, plain: true) do |rows|
        rows.group_by(&:shift).to_h { |n, list| [keys[n], list.map { Past.new(*it) }.sort_by { |past| -past.seconds }] }
      end
    end

    def columns(window)
      known = { window.column => "NULL::#{TYPES.fetch(window.column)}" }
      Past.members.map { known[it] || HISTORY_COLUMNS.fetch(it, it) }.join(", ")
    end
  end
end
