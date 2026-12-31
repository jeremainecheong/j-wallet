# frozen_string_literal: true

require "securerandom"

module Placement
  # Brings money that a refund gave a visiting wallet back to where the wallet
  # lives. First it leaves the cluster it is on, together with a promise; then
  # it arrives under the promise's id, once. Repeating all of it is harmless, so
  # a process that stops in between is made up for by the next one, and a
  # cluster that does not answer gets the money when it does.
  class Homecoming
    TABLE = Sequel[:placement][:homecomings]
    VISITORS = Visitors::TABLE

    # there: the Cluster the visitors are on.
    def initialize(home, there)
      @home = home
      @there = there.db
    end

    # Right after a refund, for the wallets that paid the order or payment.
    def after_refund(order_id: nil, payment_id: nil)
      paid = @there[Payments::TABLE].where({ order_id:, id: payment_id }.compact).select(:wallet_id)
      visitors = @there[Wallet::WALLETS].join(VISITORS, wallet_id: :id).where(Sequel[:wallets][:id] => paid)
      visitors = visitors.select(Sequel[:wallets][:id], :currency, :ledger_account_id, :cluster).all
      return if visitors.empty?

      order_id ||= @there[Payments::TABLE].where(id: payment_id).get(:order_id)
      merchant_name = Merchants.find!(@there, Orders.find!(@there, order_id)[:merchant_id])[:name]
      visitors.filter_map { leave(**it, order_id:, merchant_name:) }.each { arrive(it) }
    rescue Reach::Unreachable
      nil # The refund stands. The sweep brings the money home.
    end

    # For everything that was left halfway. Returns how many wallets got money.
    # It looks at the wallets as they were a moment ago, and so stands in
    # nobody's way.
    def call
      waiting.each { leave(**it) }
      promised = @there[TABLE].where(arrived_at: nil).order(:created_at)
      arrived, = Clusters.ask(Clusters.all(@home)) do |to|
        promised.where(cluster: to.name).limit(500).all.each { arrive(it) }.size
      end
      arrived.sum
    end

    private

    def waiting
      @there[<<~SQL].all
        SELECT w.id, w.currency, w.ledger_account_id, v.cluster
          FROM placement.visitors AS v
          JOIN wallet.wallets AS w ON w.id = v.wallet_id
          JOIN ledger.balances AS b ON b.ledger_account_id = w.ledger_account_id
               AS OF SYSTEM TIME '-3s'
         WHERE b.amount > 0 LIMIT 500
      SQL
    end

    # Returns the promise, or nil when the wallet is empty.
    def leave(id:, currency:, ledger_account_id:, cluster:, **about)
      transaction(@there) do
        amount = @there[Ledger::BALANCES].where(ledger_account_id:).for_update.get(:amount)
        next unless amount.positive?

        promise = SecureRandom.uuid
        post(@there, promise, currency, ledger_account_id, -amount)
        { id: promise, wallet_id: id, amount:, currency:, cluster:, **about }.tap { @there[TABLE].insert(**it) }
      end
    end

    def arrive(promise)
      row = promise.slice(:id, :wallet_id, :amount, :currency, :cluster, :order_id, :merchant_name)
      to = Clusters.named(@home, row[:cluster]).db
      transaction(to) do
        next if to[TABLE].insert_conflict.returning(:id).insert(**row, arrived_at: Sequel::CURRENT_TIMESTAMP).empty?

        wallet = Wallet.find!(to, row[:wallet_id])[:ledger_account_id]
        post(to, row[:id], row[:currency], wallet, row[:amount])
      end
      @there[TABLE].where(id: row[:id]).update(arrived_at: Sequel::CURRENT_TIMESTAMP)
    end

    def post(db, id, currency, wallet, amount)
      Ledger.post(db, kind: amount.positive? ? "arrived_from_other_cluster" : "sent_to_other_cluster",
                      reference_type: "placement.homecoming", reference_id: id, currency:,
                      entries: [[wallet, amount], [Ledger.platform_account(db, OTHER, currency), -amount]])
    end

    def transaction(db, &) = Jwallet::Shared::Db.transaction(db, &)
  end
end
