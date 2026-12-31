# frozen_string_literal: true

module Reports
  module Analytics
    # Compares ClickHouse with the ledger, shop by shop, at one and the same
    # moment, and has a shop that differs by a cent loaded again.
    #
    # The balances are the ledger's word for what each account holds: they change
    # in the transaction that writes the postings, and the integrity job
    # adds the postings up every hour. ClickHouse must arrive at the same from
    # nothing but the rows it was given.
    class Audit
      DUE = <<~SQL
        SELECT merchant_id FROM reports.loads WHERE epoch = :epoch AND through > 0 AND through <= :resolved::DECIMAL
         ORDER BY checked_at NULLS FIRST LIMIT :most
      SQL
      LEDGER = <<~SQL
        WITH own AS (SELECT id, owner_id, currency, purpose FROM ledger.ledger_accounts
                      WHERE owner_type = 'merchant' AND owner_id IN :shops)
        SELECT owner_id, currency, purpose, sum(amount)::INT8 AS amount FROM (
          SELECT own.owner_id, own.currency, own.purpose, b.amount FROM own
            INNER LOOKUP JOIN ledger.balances AS b ON b.ledger_account_id = own.id
          UNION ALL
          SELECT own.owner_id, own.currency, own.purpose, s.amount FROM own
            INNER LOOKUP JOIN ledger.balance_shards AS s ON s.ledger_account_id = own.id)
         AS OF SYSTEM TIME '%s' GROUP BY 1, 2, 3 HAVING sum(amount) <> 0
      SQL
      # What each account holds, what the reports' net comes to, and what items and refunds come to against what was paid.
      CLICKHOUSE = <<~SQL
        SELECT merchant_id, currency, purpose, sum(change) AS amount FROM %<changes>s FINAL WHERE %<where>s
         GROUP BY merchant_id, currency, purpose HAVING amount != 0
        UNION ALL
        SELECT merchant_id, currency, 'all' AS purpose, sum(net) AS amount FROM %<events>s FINAL WHERE %<where>s
         GROUP BY merchant_id, currency HAVING amount != 0
        UNION ALL
        SELECT merchant_id, currency, 'items' AS purpose, sum(amount) AS amount FROM (
          SELECT merchant_id, currency, amount FROM %<items>s FINAL WHERE %<where>s
          UNION ALL
          SELECT merchant_id, currency, -gross FROM %<events>s FINAL WHERE %<where>s AND type IN ('payment', 'refund', 'refund_failed'))
         GROUP BY merchant_id, currency HAVING amount != 0
      SQL

      # Stands in reports.loads.through for a shop that no report may be read of and no loader may load.
      WITHDRAWN = (2**63) - 1
      # Emptying a shop is three requests, each given up after a minute.
      CLAIM = "10 minutes"

      def initialize(db, client:, log:, grace: Analytics::ANSWER_SECONDS + 2)
        @db = db
        @client = client
        @log = log
        @grace = grace
      end

      # Checks the shops that were not looked at for longest. Returns the ones that differ.
      def call(most: 200)
        epoch = Epoch.newest(@db)
        resolved = epoch && epoch[:version] == VERSION && Epoch.resolved(@db, epoch[:epoch]) or return []
        finish(epoch[:epoch])
        shops = @db.fetch(DUE, epoch: epoch[:epoch], resolved:, most:).select_map(:merchant_id)
        return [] if shops.empty?

        moment = resolved.to_i - 1
        wrong = differences(Store.new(@client, epoch[:epoch]), shops, moment)
        fine = shops - wrong.keys
        @db[Epoch::LOADS].where(epoch: epoch[:epoch], merchant_id: fine).update(checked_at: Sequel.function(:now)) if fine.any?
        wrong.each { |merchant_id, found| repair(epoch[:epoch], merchant_id, found) }
        wrong.keys
      end

      # {shop => [[currency, account, in the ledger, in ClickHouse]]}
      def differences(store, shops, moment)
        ledger = @db.fetch(format(LEDGER, "#{moment}.0"), shops:).to_hash(%i[owner_id currency purpose], :amount)
        ledger.group_by { |(shop, currency, _), _| [shop, currency] }.each do |key, accounts|
          all = accounts.sum(&:last)
          ledger[[*key, "all"]] = all unless all.zero?
        end
        found = @client.rows(clickhouse(store), { moment:, shops: "[#{shops.map { "'#{it}'" }.join(',')}]" })
                       .to_h { [it.values_at(:merchant_id, :currency, :purpose), it[:amount]] }
        wrong = (ledger.keys | found.keys).reject { ledger[it] == found[it] }
        wrong.group_by(&:first).transform_values { |keys| keys.map { [*it.drop(1), ledger[it].to_i, found[it].to_i] } }
      end

      private

      def clickhouse(store)
        format(CLICKHOUSE, **%i[changes events items].to_h { [it, store.table(it)] },
                           where: "merchant_id IN {shops:Array(UUID)} AND committed <= {moment:Int64}")
      end

      # New readers go back to CockroachDB at once, and those that are reading get the time to finish before the
      # rows go. Only then may the loader bring the shop in again: before, its new rows would go with the old.
      def repair(epoch, merchant_id, found)
        @log.error(event: "reports_feed.differs", merchant_id:, accounts: found.first(10))
        @db[Epoch::LOADS].where(epoch:, merchant_id:).update(through: WITHDRAWN, checked_at: nil)
        empty(epoch, merchant_id)
      end

      # Shops that another check withdrew and did not get to empty.
      def finish(epoch)
        @db[Epoch::LOADS].where(epoch:, through: WITHDRAWN).select_map(:merchant_id).each { empty(epoch, it) }
      end

      # Only one process empties a shop, or a slow second one would do it after it was loaded again.
      def empty(epoch, merchant_id)
        withdrawn = @db[Epoch::LOADS].where(epoch:, merchant_id:, through: WITHDRAWN)
        claim = withdrawn.where(Sequel.lit("checked_at IS NULL OR checked_at < now() - INTERVAL '#{CLAIM}'"))
        return if claim.update(checked_at: Sequel.function(:now)).zero?

        sleep(@grace)
        Store.new(@client, epoch).forget(merchant_id)
        withdrawn.update(through: Sequel.lit("-cluster_logical_timestamp()"), checked_at: nil)
      end
    end
  end
end
