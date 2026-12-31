# frozen_string_literal: true

module Reports
  module Analytics
    # A shop's books at the moment of asking: ClickHouse has everything that was
    # committed up to `moment`, the ledger is asked for what came after. A
    # change belongs to exactly one of the two, because both go by the time the
    # database committed it, so a report is exact although ClickHouse is seconds behind.
    class Snapshot
      # Further behind than this, the ledger would have too much to add up.
      STALE = "2 minutes"
      # A row carries the time its transaction began. None lives this long: core
      # closes a connection after a minute.
      LONGEST_TRANSACTION = "5 minutes"

      # A shop that another cluster looks after, or did when ClickHouse last heard, has rows here that
      # came late under their old time.
      USABLE = <<~SQL.freeze
        SELECT e.epoch, (floor(r.resolved)::INT8 - 1) AS moment,
               to_timestamp(r.resolved::FLOAT8 / 1e9) - INTERVAL '#{LONGEST_TRANSACTION}' AS starts, now() + INTERVAL '1 minute' AS ends
          FROM (SELECT epoch, version FROM reports.epochs ORDER BY epoch DESC LIMIT 1) AS e
          JOIN LATERAL (SELECT min(resolved) AS resolved FROM reports.positions WHERE epoch = e.epoch) AS r ON true
          JOIN reports.loads AS l ON l.epoch = e.epoch AND l.merchant_id = :merchant_id AND l.through > 0 AND l.through < r.resolved - 1
          JOIN onboarding.merchants AS m ON m.id = l.merchant_id AND m.lives_here
         WHERE e.version = :version AND to_timestamp(r.resolved::FLOAT8 / 1e9) > now() - INTERVAL '#{STALE}'
           AND NOT EXISTS (SELECT 1 FROM placement.gates AS g WHERE g.merchant_id = m.id
                              AND g.changed_at > to_timestamp(r.resolved::FLOAT8 / 1e9) - INTERVAL '#{LONGEST_TRANSACTION}')
      SQL

      # nil when ClickHouse cannot answer for this shop.
      def self.open(db, client, merchant_id)
        found = db.fetch(USABLE, merchant_id:, version: VERSION).first
        found && new(db, client, merchant_id, **found)
      end

      def initialize(db, client, merchant_id, epoch:, moment:, starts:, ends:)
        @db = db
        @client = client
        @merchant_id = merchant_id
        @store = Store.new(client, epoch)
        @moment = moment
        @starts = starts
        @ends = ends
      end

      # Runs sql in ClickHouse with <table> standing for the shop's rows between two times, in one currency.
      # filters: {column => value}
      def rows(table, sql, starts:, ends:, filters: {}, **params)
        where = ["at >= {starts:DateTime64(6, 'UTC')}", "at < {ends:DateTime64(6, 'UTC')}",
                 *filters.map { |name, _| "#{name} = {only_#{name}:#{name == :location_id ? 'UUID' : 'String'}}" }].join(" AND ")
        names = Store.names(table).join(", ")
        source = "SELECT #{names} FROM #{@store.table(table)} FINAL " \
                 "WHERE merchant_id = {shop:UUID} AND committed <= {moment:Int64} AND #{where}"
        source += " UNION ALL SELECT #{names} FROM #{sent(table)} WHERE #{where}" if latest[table]
        @client.rows("WITH rows AS (#{source}) #{sql}", {
                       shop: @merchant_id, moment: @moment, starts: time(starts), ends: time(ends), **params,
                       **filters.transform_keys { "only_#{it}" }
                     }, do_not_merge_across_partitions_select_final: 1, prefer_column_name_to_alias: 1)
      end

      # The last seconds, from the ledger. Read once for all of a report, and before anything is asked side by side.
      def latest = @latest ||= Rows.since(@db, @merchant_id, moment: @moment, starts: @starts, ends: @ends)

      private

      # In base64, so that nothing a shop calls its items can be taken for SQL.
      def sent(table)
        "format(JSONEachRow, '#{Store.structure(table).gsub("'", "''")}', base64Decode('#{[latest[table]].pack('m0')}'))"
      end

      def time(at) = at.getutc.strftime("%Y-%m-%d %H:%M:%S.%6N")
    end
  end
end
