# frozen_string_literal: true

module Jwallet
  module Demo
    class Burst
      # Asks the database, after a burst, whether the books are right. It
      # trusts nothing the burst kept except the answers people were given.
      class Proof
        Check = Data.define(:name, :ok, :found, :expected, :looked_at, :sql)

        # paid: how many payments were made, and told: {transfer_id => journal_id} of what people were told about them.
        # since: the database's clock just before the first of them.
        def initialize(db, people, paid:, told:, since:, lowest:, snapshots:)
          @db = db
          @people = people
          @paid = paid
          @told = told
          @since = since
          @lowest = lowest
          @snapshots = snapshots
        end

        def call = [total, recount, once, balanced, floor]

        private

        def total
          rows = read(<<~SQL, "accounts" => accounts)
            SELECT sum(amount) AS held, count(*) AS wallets
              FROM ledger.balances
             WHERE ledger_account_id IN :accounts
          SQL
          check("total", rows.first[:held].to_i, People::TOTAL, rows.first[:wallets])
        end

        # Every line ever written for the twelve, added up again from nothing.
        def recount
          rows = read(<<~SQL, "accounts" => accounts)
            SELECT b.ledger_account_id, b.amount AS kept, sum(p.amount) AS recounted, count(*) AS lines
              FROM ledger.balances b
              JOIN ledger.postings p ON p.ledger_account_id = b.ledger_account_id
             WHERE b.ledger_account_id IN :accounts
             GROUP BY b.ledger_account_id, b.amount
          SQL
          check("recount", rows.count { |row| row[:kept] == row[:recounted].to_i }, @people.all.size, rows.sum { it[:lines] })
        end

        # What the database has against what people were told: one row for each, no more and no fewer.
        def once
          rows = read(<<~SQL, "wallets" => @people.wallet_ids, "since" => @since)
            SELECT id, journal_id
              FROM wallet.transfers
             WHERE from_wallet_id IN :wallets AND created_at > :since
          SQL
          @written = rows.to_h { [it[:id], it[:journal_id]] }
          strangers = @written.count { |id, _| !@told.key?(id) }
          missing = @told.count { |id, _| !@written.key?(id) }
          check("once", @written.size, @paid, rows.size, right: strangers.zero? && missing.zero? && @written.size == @paid)
        end

        def balanced
          return Check.new(name: "balanced", ok: true, found: 0, expected: 0, looked_at: 0, sql: @sql) if @written.empty?

          rows = read(<<~SQL, "journals" => @written.values)
            SELECT journal_id, sum(amount) AS off, count(*) AS lines
              FROM ledger.postings
             WHERE journal_id IN :journals
             GROUP BY journal_id
          SQL
          check("balanced", rows.count { |row| row[:off].to_i.zero? && row[:lines] == 2 }, @written.size, rows.sum { it[:lines] })
        end

        def floor
          lowest = [@lowest, *@people.balances].compact.min
          @sql = Watcher::SNAPSHOT
          Check.new(name: "floor", ok: !lowest.negative?, found: lowest, expected: 0, looked_at: @snapshots, sql: @sql)
        end

        def accounts = @people.account_ids

        def read(sql, given)
          @sql = sql.strip
          @db.fetch(sql, given.transform_keys(&:to_sym)).all
        end

        def check(name, found, expected, looked_at, right: found == expected)
          Check.new(name:, ok: right, found:, expected:, looked_at: looked_at.to_i, sql: @sql)
        end
      end
    end
  end
end
