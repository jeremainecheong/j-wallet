# frozen_string_literal: true

require "json"
require "time"

module Risk
  # Reads what a check needs, in two queries. This pack depends on no other,
  # so the first one reads their tables directly: ids, owners and dates only.
  class Store
    Facts = Data.define(:attempt, :picture)

    # What the attempt is about, by operation. Every one gives the same columns.
    ORDER = <<~SQL
      SELECT o.amount, o.currency, o.merchant_id, %<buyer>s AS buyer_id, NULL::UUID AS counterparty_id, false AS sent_before,
             'payment:' || o.id::STRING AS subject
        FROM orders.orders AS o WHERE o.id = :order_id
    SQL
    SUBJECTS = {
      # A payment whose order is only made together with it.
      "new_order" => <<~SQL,
        SELECT :amount::INT8 AS amount, :currency::STRING AS currency, :merchant_id::UUID AS merchant_id, :buyer_id::UUID AS buyer_id,
               NULL::UUID AS counterparty_id, false AS sent_before, '' AS subject
      SQL
      "card_payment" => format(ORDER, buyer: ":buyer_id::UUID"),
      "wallet_payment" => format(ORDER, buyer: "(SELECT w.owner_id FROM wallet.wallets AS w WHERE w.id = :from_wallet_id)"),
      "top_up" => <<~SQL,
        SELECT :amount::INT8 AS amount, :currency::STRING AS currency, NULL::UUID AS merchant_id, w.owner_id AS buyer_id,
               NULL::UUID AS counterparty_id, false AS sent_before, 'top_up:' || w.owner_id::STRING AS subject
          FROM wallet.wallets AS w WHERE w.id = :to_wallet_id
      SQL
      "transfer" => <<~SQL,
        SELECT :amount::INT8 AS amount, :currency::STRING AS currency, NULL::UUID AS merchant_id, w.owner_id AS buyer_id,
               r.owner_id AS counterparty_id,
               EXISTS (SELECT 1 FROM wallet.transfers AS t WHERE t.from_wallet_id = w.id AND t.to_wallet_id = r.id) AS sent_before,
               'transfer:' || w.owner_id::STRING || ':' || r.owner_id::STRING AS subject
          FROM wallet.wallets AS w, wallet.wallets AS r WHERE w.id = :from_wallet_id AND r.id = :to_wallet_id
      SQL
      "payout" => <<~SQL
        SELECT :amount::INT8 AS amount, :currency::STRING AS currency, m.id AS merchant_id, NULL::UUID AS buyer_id,
               NULL::UUID AS counterparty_id, false AS sent_before, 'payout:' || m.id::STRING AS subject
          FROM onboarding.merchants AS m WHERE m.id = :merchant_id
      SQL
    }.freeze

    FACTS = <<~SQL
      WITH a AS (%<subject>s)
      SELECT a.*,
             (SELECT created_at FROM identity.buyer_accounts WHERE buyer_id = a.buyer_id) AS account_opened_at,
             (SELECT created_at FROM identity.buyer_accounts WHERE buyer_id = a.counterparty_id) AS recipient_opened_at,
             (SELECT created_at FROM onboarding.merchants WHERE id = a.merchant_id) AS shop_opened_at,
             (SELECT first_seen_at FROM risk.devices WHERE buyer_id = a.buyer_id AND device_key = :device_key) AS device_seen_at,
             (SELECT min(first_seen_at) FROM risk.devices WHERE buyer_id = a.buyer_id) AS first_device_at,
             EXISTS (SELECT 1 FROM risk.reviews AS r WHERE r.subject = a.subject AND r.status = 'DECLINED'
                        AND r.decided_at > now() - INTERVAL '30 days') AS declined_before,
             (SELECT json_agg(json_build_object('kind', e.kind, 'value', e.value, 'treatment', e.treatment)) FROM risk.entries AS e
               WHERE e.removed_at IS NULL AND (e.merchant_id IS NULL OR e.merchant_id = a.merchant_id)
                 AND e.value IN (a.buyer_id::STRING, a.counterparty_id::STRING, a.merchant_id::STRING, :card_key, :address_key,
                                 :device_key)) AS entries,
             (SELECT id FROM orders.till_sales WHERE order_id = :order_id::UUID) AS sale_id,
             s.strictness, s.guest_limit
        FROM a LEFT JOIN risk.shop_settings AS s ON s.merchant_id = a.merchant_id
    SQL
    NEEDED = { "card_payment" => %i[order_id], "wallet_payment" => %i[order_id from_wallet_id], "top_up" => %i[to_wallet_id],
               "new_order" => %i[merchant_id buyer_id], "transfer" => %i[from_wallet_id to_wallet_id],
               "payout" => %i[merchant_id] }.freeze
    NOTHING = { order_id: nil, buyer_id: nil, merchant_id: nil, from_wallet_id: nil, to_wallet_id: nil }.freeze
    GIVEN = %i[amount currency card_key address_key device_key].freeze
    # What only some windows read of a row, and its type.
    EXTRA = { device_key: :text, sale_id: :uuid }.freeze
    private_constant :EXTRA, :GIVEN, :ORDER, :SUBJECTS, :FACTS, :NEEDED, :NOTHING

    def initialize(db)
      @db = db
    end

    # The attempt with everything about it filled in, and what is known about
    # the people in it. nil when what it names does not exist.
    def facts(given, ids)
      ids = NOTHING.merge(ids)
      source = given.fetch(:operation)
      source = "new_order" if PAYMENTS.include?(source) && ids[:order_id].nil?
      return unless NEEDED.fetch(source).all? { Jwallet::Shared::Ids.uuid?(ids[it]) }

      row = facts_statement(source).call({ amount: 0, currency: "USD" }.merge(given.slice(*GIVEN), ids)).first or return
      attempt = Attempt.build(**given, **row.slice(:amount, :currency, :buyer_id, :merchant_id, :counterparty_id, :sale_id),
                              order_id: ids[:order_id])
      Facts.new(attempt:, picture: picture(row))
    end

    # { part => [Past] }, newest first.
    def history(attempt)
      windows = Windows.for(attempt)
      return {} if windows.empty?

      values = windows.flat_map do |window, key|
        [[window.part, key], [:"#{window.part}_since", (attempt.at - window.seconds).utc.iso8601(6)]]
      end.to_h
      rows = history_statement(attempt.operation, windows.map(&:first)).call(values).group_by { it.delete(:part).to_sym }
      rows.transform_values { |list| list.map { Past.new(**it) }.sort_by { |past| -past.seconds } }
    end

    # A browser not seen with this buyer before is noted, so that it stops
    # being new a day from now.
    def note_device(attempt, picture)
      return unless attempt.buyer_id && attempt.device_key && picture.device_seen_at.nil?

      Writer.device(attempt.buyer_id, attempt.device_key)
    end

    private

    def picture(row)
      entries = row[:entries].is_a?(String) ? JSON.parse(row[:entries]) : row[:entries]
      known = row.slice(:account_opened_at, :recipient_opened_at, :shop_opened_at, :device_seen_at, :first_device_at,
                        :sent_before, :declined_before, :guest_limit)
      Picture.empty.with(**known, entries: entries || [], strictness: row[:strictness] || "STANDARD")
    end

    # Both queries are prepared: the database plans each of them once for a
    # connection, and planning took longer than running them.
    def facts_statement(source)
      statement(:"risk_facts_#{source}") do
        names = GIVEN + NOTHING.keys
        @db.fetch(format(FACTS, subject: SUBJECTS.fetch(source)), names.to_h { [it, :"$#{it}"] })
      end
    end

    def history_statement(operation, windows)
      statement(:"risk_history_#{operation}_#{windows.map(&:part).join('_')}") do
        windows.map { look_up(it) }.reduce { |all, one| all.union(one, all: true, from_self: false) }
      end
    end

    # Sequel keeps prepared statements by name and prepares them again on a
    # new connection.
    def statement(name) = @db.prepared_statement(name) || yield.prepare(:select, name)

    def look_up(window)
      rows = @db[Writer::ASSESSMENTS].where(window.column => :"$#{window.part}")
                                     .where(Sequel[:created_at] > Sequel.cast(:"$#{window.part}_since", :timestamptz))
      rows = rows.where(operation: window.only) if window.only
      rows.reverse(:created_at).limit(window.limit)
          .select(Sequel.cast(window.part.to_s, :text).as(:part), *(Past.members - [:seconds, *EXTRA.keys]),
                  *EXTRA.map { |name, type| window.also.include?(name) ? name : Sequel.cast(nil, type).as(name) },
                  Sequel.cast(Sequel.extract(:epoch, :created_at), :float).as(:seconds)).from_self
    end
  end
end
