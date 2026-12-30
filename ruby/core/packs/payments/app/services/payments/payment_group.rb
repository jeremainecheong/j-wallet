# frozen_string_literal: true

require "securerandom"

module Payments
  # Pays many orders from many wallets in one transaction. It writes what
  # WalletPayment writes for each, in a fixed number of statements whatever the
  # size of the group: read the keys, lock the orders, merchants, wallets,
  # reward members and balances, decide each payment in memory, write it all.
  # What to lock follows from things that never change (an order's merchant, a
  # wallet's owner and account), so these are looked up first, and all the
  # locks are then one round trip.
  #
  # Each payment is still its own: it has its own key, journal, events and
  # answer, one that is refused leaves the others alone, and nobody is told
  # "paid" before the transaction that says so has committed.
  #
  # Locks are taken in WalletPayment's order, and by id within a kind, so
  # groups and single payments can run side by side.
  #
  # Only plain payments are made here. The answer for any other is ALONE: an
  # order with a discount, stock, prepaid money or the like, one that a fraud
  # check wants to look at, one whose key or order is in the group already, and
  # one at a shop that lives on another database cluster (Merchants::Elsewhere).
  class PaymentGroup
    ALONE = :alone
    OPERATION = WalletPayment::OPERATION
    PAYMENT = { id: "UUID", order_id: "UUID", method: "STRING", wallet_id: "UUID", amount: "INT8", fee: "INT8",
                currency: "STRING", status: "STRING", journal_id: "UUID" }.freeze
    # Answers for one payment. Anything else that goes wrong is about the group.
    ITS_OWN = [Orders::NotFound, Wallet::NotFound, Wallet::InvalidRequest, Merchants::NotFound, Merchants::InvalidRequest,
               Onboarding::NotEligible, InvalidRequest].freeze
    BULK = Jwallet::Shared::Bulk
    private_constant :BULK, :PAYMENT, :ITS_OWN

    Request = Data.define(:actor, :key, :order_id, :wallet_id, :expected, :origin, :traceparent) do
      def id = [actor, key]
      # The same as WalletPayment's, so either way answers the other's repeats.
      def params = { order_id:, wallet_id: }
    end

    # What was paid just now: the result, as it is kept, and the order's row.
    Paid = Data.define(:result, :order)

    # Pays with whoever else is paying at about the same time. Returns Paid,
    # the result when it was paid before, or ALONE. Raises what WalletPayment raises.
    def self.pay(db, actor:, key:, order_id:, wallet_id:, expected:)
      Jwallet::Shared::GroupCommit.for(:payments, db, key: :wallet_id.to_proc) { new(db).call(it) }
                                  .submit(Request.new(actor:, key:, order_id:, wallet_id:, expected:, origin: Risk.origin,
                                                      traceparent: Jwallet::Shared::Outbox.traceparent))
    end

    def initialize(db)
      @db = db
    end

    # Returns an answer for each request in order.
    def call(requests)
      asked = requests.uniq(&:id).uniq(&:order_id).select { takes?(it) }
      checks = asked.zip(Risk.check_wallet_payments(asked.map { risk_request(it) })).to_h
      answers = Jwallet::Shared::GroupCommit.in_halves(asked, name: :payments) { pay(it, checks) }
      requests.map { |request| answers.fetch(request, ALONE) }
    end

    private

    def takes?(request)
      Idempotency::Batch.takes?(request) && [request.order_id, request.wallet_id].all? { Jwallet::Shared::Ids.uuid?(it) }
    end

    def risk_request(request)
      { **request.to_h.slice(:actor, :key, :origin, :order_id), from_wallet_id: request.wallet_id }
    end

    # {request => answer}
    def pay(requests, checks)
      parties = BULK.read(@db, orders: Orders.parties(@db, requests.map(&:order_id)),
                               wallets: Wallet.owners(@db, requests.map(&:wallet_id)))
      answers = Jwallet::Shared::Db.transaction(@db) { Attempt.new(@db, requests, checks, parties).call }
      answers.each { |request, answer| checks.fetch(request).record(answer.result.fetch("payment_id")) if answer.is_a?(Paid) }
    end

    # One try at the transaction. It may have to run again, so all it works
    # out is in here and none of it is kept outside.
    class Attempt
      def initialize(db, requests, checks, parties)
        @db = db
        @requests = requests
        @checks = checks
        @parties = parties
        @batch = Idempotency::Batch.new(db, operation: OPERATION, requests:, refusals: WalletPayment::REFUSALS, errors: ITS_OWN)
        @visits = Rewards::Visits.new(db)
        @book = Ledger.book(db)
        @paid = {}
      end

      def call
        read
        @batch.replay(@settled)
        @batch.open.each { |request| @batch.leave(request, ALONE) unless ours?(request) }
        @visits.prepare(to_pay, pending: @pending)
        @batch.open.each { |request| @batch.answer(request) { decide(request) } }
        write
        @batch.answers.to_h do |request, answer|
          [request, @paid.key?(request) ? Paid.new(answer, @paid[request][:after]) : answer]
        end
      end

      private

      # The answers there are, and everything the payments touch, locked in core's order.
      def read
        orders, wallets = @parties.values_at(:orders, :wallets)
        fees = Ledger.platform_account(@db, "fee_revenue", orders.each_value.first&.fetch(:currency) || "USD")
        shops = orders.values.map { it.values_at(:merchant_id, :currency) }
        found = BULK.read(@db, settled: @batch.reading,
                               orders: Orders.lock_all(@db, @requests.map(&:order_id)),
                               merchants: Merchants.lock_payable_all(@db, shops.map(&:first)),
                               wallets: Wallet.lock_all(@db, @requests.map(&:wallet_id)),
                               members: @visits.locking(members(orders, wallets)),
                               pending: Funds.merchant_pending_accounts(@db, shops),
                               balances: @book.holding(wallets.values.map { it[:ledger_account_id] }),
                               shard: @book.free_shard(fees))
        @settled, @orders, @merchants, @wallets, @pending = found.values_at(:settled, :orders, :merchants, :wallets, :pending)
      end

      def members(orders, wallets)
        @requests.filter_map do |request|
          order = orders[request.order_id]
          wallet = wallets[request.wallet_id]
          [order[:merchant_id], wallet[:owner_id], order[:currency]] if order && wallet
        end
      end

      # False for what needs more than this class does, and for an order made
      # since the parties were looked up, whose merchant is not locked. What a
      # copy of an order says, when the shop lives elsewhere, is no answer to anyone.
      def ours?(request)
        order = @orders[request.order_id] or return true
        return false if @merchants[order[:merchant_id]].is_a?(Merchants::Elsewhere)

        known = { order_id: order[:id], **order.slice(:amount, :currency, :merchant_id) }
        @merchants.key?(order[:merchant_id]) && Orders.plain?(order) && @checks.fetch(request).clear?(**known)
      end

      # [merchant, buyer_id, currency] of what looks payable so far.
      def to_pay
        @batch.open.filter_map do |request|
          order = @orders[request.order_id]
          merchant = order && @merchants[order[:merchant_id]]
          wallet = @wallets[request.wallet_id]
          [merchant, wallet[:owner_id], order[:currency]] if wallet && merchant.is_a?(Hash) && order[:status] == "CREATED"
        end
      end

      # In the order WalletPayment checks things, so that both say the same.
      def decide(request)
        order = @orders[request.order_id] or raise Orders::NotFound, "order #{request.order_id} not found"
        Orders.check_payable!(order, expected: request.expected)
        raise InvalidRequest, "wallet payments support CAPTURE orders only until holds land" unless order[:intent] == "CAPTURE"

        merchant = @merchants.fetch(order[:merchant_id])
        raise merchant if merchant.is_a?(Exception)

        settle(request, order, merchant, Wallet.usable!(@wallets[request.wallet_id], request.wallet_id, order[:currency]))
      end

      def settle(request, order, merchant, wallet)
        amount, currency = order.values_at(:amount, :currency)
        fee = Payments.fee_for(amount, merchant, method: "WALLET")
        payment_id = SecureRandom.uuid
        pending = @pending.fetch([merchant[:id], currency])
        journal_id = @book.post(kind: "wallet_payment", reference_type: "payments.payment", reference_id: payment_id, currency:,
                                entries: WalletPayment.entries(@db, wallet:, merchant:, currency:, paid: amount, reward: 0, fee:,
                                                                    pending:))
        reward = @visits.record!(@book, merchant:, buyer_id: wallet[:owner_id], currency:, payment_id:, paid: amount,
                                        fee_saved: WalletPayment.fee_saved(merchant, paid: amount, fee:))
        @paid[request] = { order:, after: order.merge(status: "COMPLETED"), payment_id:, journal_id:, wallet_id: wallet[:id],
                           fee:, traceparent: request.traceparent }
        { "payment_id" => payment_id, "journal_id" => journal_id, "order_id" => order[:id], "fee_minor" => fee,
          **(reward ? { "reward" => reward } : {}) }
      end

      def write
        keys = @batch.settle_sql or return
        return @db.run(keys) if @paid.empty?

        completed, events = Orders.complete_all_sql(@db, @paid.values)
        events += @paid.values.map { succeeded(it) }
        @book.write!(also: [keys, completed, payments_sql, Jwallet::Shared::Outbox.insert_all_sql(@db, events), *@visits.writes])
      end

      def payments_sql
        rows = @paid.values.map do |paid|
          order = paid[:order]
          [paid[:payment_id], order[:id], "WALLET", paid[:wallet_id], order[:amount], paid[:fee], order[:currency], "SUCCEEDED",
           paid[:journal_id]]
        end
        BULK.insert_sql(@db, TABLE, PAYMENT, rows)
      end

      def succeeded(paid)
        payload = WalletPayment.event_payload(paid[:order], payment_id: paid[:payment_id], amount: paid[:order][:amount],
                                                            fee: paid[:fee])
        { topic: EVENTS_TOPIC, partition_key: paid[:order][:id], event_type: "payment.succeeded", payload:,
          traceparent: paid[:traceparent] }
      end
    end
    private_constant :Attempt
  end
end
