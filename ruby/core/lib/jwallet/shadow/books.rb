# frozen_string_literal: true

require "sequel"
require_relative "comparison"

module Jwallet
  module Shadow
    # Compares what the two versions left behind: how many rows each table has,
    # what its amounts add up to, how many rows are in each state, and the
    # balance of every account. An answer can be right while the event that
    # sends the receipt was never written, and only this would notice.
    class Books
      Difference = Comparison::Difference

      # Rows that are not about what was asked, with the reason.
      LEFT_OUT = {
        "ledger.balance_shards" => "each payment picks one of 16 parts of a balance at random",
        "risk.assessments" => "a check for fraud gives up when it takes too long. What it decided shows in the answers",
        "public.schema_lock" => "belongs to migrations", "public.schema_migrations" => "belongs to migrations"
      }.freeze
      AMOUNTS = /amount|_minor\z|fee|total|balance|price|quantity|stock|\Aused|spent|cap\z|tip|tax/
      STATES = %w[status kind type event_type state currency purpose method outcome reason category topic role tier owner_type
                  operation].freeze

      def initialize(old:, new:)
        @old = old
        @new = new
      end

      def call = tables + accounts

      # Every journal adds up to zero, and every balance is the sum of its lines.
      def self.balanced?(db)
        uneven = db[<<~SQL].get(:n)
          SELECT count(*) AS n FROM (SELECT 1 FROM ledger.postings GROUP BY journal_id HAVING sum(amount) <> 0)
        SQL
        off = db[<<~SQL].get(:n)
          SELECT count(*) AS n FROM (
            SELECT ledger_account_id, sum(amount) AS amount FROM (
              SELECT ledger_account_id, amount FROM ledger.account_totals UNION ALL
              SELECT ledger_account_id, -amount FROM ledger.postings)
            GROUP BY ledger_account_id HAVING sum(amount) <> 0)
        SQL
        uneven.zero? && off.zero?
      end

      private

      # Only tables both have: a new one is no difference to anybody yet.
      def tables
        old, new = both { columns(it) }
        shared = ((old.keys & new.keys) - LEFT_OUT.keys).to_h { [it, old[it] & new[it]] }
        old, new = both { |db| shared.flat_map { |table, columns| facts(db, table, columns) } }
        old.zip(new).filter_map do |(what, before), (_, after)|
          Difference.new(field: what, old: before, new: after) unless before == after
        end
      end

      # The same of either side, at the same time.
      def both(&) = [@old, @new].map { |db| Thread.new(db, &) }.map(&:value)

      def columns(db)
        db[<<~SQL].all.group_by { it[:name] }.transform_values { |rows| rows.map { [it[:column_name], it[:data_type]] } }
          SELECT c.table_schema || '.' || c.table_name AS name, c.column_name, c.data_type
          FROM information_schema.columns c JOIN information_schema.tables t USING (table_schema, table_name)
          WHERE t.table_type = 'BASE TABLE' AND c.table_schema NOT IN ('crdb_internal', 'information_schema', 'pg_catalog', 'pg_extension')
          ORDER BY name, c.ordinal_position
        SQL
      end

      # [[what, value]], in the same order on both sides.
      def facts(db, table, columns)
        numbers = named(columns, %w[bigint integer numeric]).grep(AMOUNTS)
        sums = numbers.map { %(, sum("#{it}")::STRING AS "#{it}") }.join
        row = db["SELECT count(*) AS rows#{sums} FROM #{table}"].first
        facts = [["rows", row[:rows]]] + numbers.map { ["sum of #{it}", row[it.to_sym]] } +
                named(columns, ["jsonb"]).flat_map { inside(db, table, it) } +
                (named(columns, ["text"]) & STATES).map { ["by #{it}", tally(db, table, it)] }
        facts.map { |what, value| ["#{table} #{what}", value] }
      end

      def named(columns, types) = columns.filter_map { |name, type| name if types.include?(type) }

      def tally(db, table, column)
        db[%(SELECT "#{column}" AS state, count(*) AS n FROM #{table} GROUP BY 1)].to_hash(:state, :n)
      end

      # What documents such as events say: how many have each key, and what its amounts add up to.
      def inside(db, table, column)
        rows = db[<<~SQL].all
          SELECT e.key, count(*) AS n, sum(IF(json_typeof(e.value) = 'number', e.value::STRING::DECIMAL, 0))::STRING AS total
          FROM #{table} AS t, jsonb_each(IF(json_typeof(t."#{column}") = 'object', t."#{column}", '{}')) AS e (key, value)
          GROUP BY e.key ORDER BY e.key
        SQL
        [["#{column} keys", rows.to_h { [it[:key], it[:n]] }],
         ["#{column} amounts", rows.select { AMOUNTS.match?(it[:key]) }.to_h { [it[:key], it[:total]] }]]
      end

      # An account from before the copies has one id on both. A newer one has two, which an answer may never have
      # named, so those are compared as a whole.
      def accounts
        old, new = both { balances(it) }
        shared = old.keys & new.keys
        moved = shared.reject { old[it] == new[it] }
        older, newer = [old, new].map { |side| side.except(*shared).values.sort_by(&:to_s) }
        differences = moved.map do |id|
          Difference.new(field: "balance of #{old[id].first(2).join(' ')} #{id}", old: old[id].last, new: new[id].last)
        end
        return differences if older == newer

        differences << Difference.new(field: "balances of new accounts", old: (older - newer).first(5),
                                      new: (newer - older).first(5))
      end

      def balances(db)
        db[<<~SQL].to_hash(:id).transform_values { [it[:owner_type], it[:purpose], it[:currency], it[:amount].to_i] }
          SELECT a.id::STRING AS id, a.owner_type, a.purpose, a.currency, t.amount
          FROM ledger.ledger_accounts a LEFT JOIN (SELECT ledger_account_id, sum(amount) AS amount FROM ledger.account_totals GROUP BY 1) t
            ON t.ledger_account_id = a.id
        SQL
      end
    end
  end
end
