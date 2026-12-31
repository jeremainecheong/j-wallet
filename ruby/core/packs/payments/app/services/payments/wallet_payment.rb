# frozen_string_literal: true

require "securerandom"

module Payments
  # Pays an order from a wallet in one transaction: one journal moving the
  # amount from the wallet to the merchant's pending account and the platform
  # fee to fee revenue, the payment row, the order's completion and the
  # outbox events. At a shop with rewards the buyer may cover part or all of
  # the order with credit they earned there, which the shop set aside then;
  # the fee is charged only on what came from the wallet.
  #
  # Locks are taken in one fixed order across all of core, so no two
  # transactions can wait on each other in a cycle:
  #   order (exclusive) -> merchant (shared) -> wallets (shared, by id)
  #   -> reward member (exclusive) -> ledger balances (exclusive, by ledger account id)
  class WalletPayment
    OPERATION = "payments.wallet"
    # Final for the key: a buyer told no must not find the order paid later.
    REFUSALS = { Ledger::InsufficientFunds => %i[ledger_account_id], Orders::NotPayable => %i[message],
                 Rewards::Changed => %i[message], **Risk::REFUSALS }.freeze

    # What a payment is made of, for PaymentGroup too.
    class << self
      # Buyer and reward pay the full amount between them; the merchant gets it less the fee, and the
      # platform keeps the fee. Zero legs are left out (a ledger posting is
      # never zero).
      def entries(db, wallet:, merchant:, currency:, paid:, reward:, fee:,
                  pending: Funds.merchant_pending_account(db, merchant[:id], currency))
        entries = [
          [wallet[:ledger_account_id], -paid],
          [pending, paid + reward - fee],
          [Ledger.platform_account(db, "fee_revenue", currency), fee]
        ]
        entries << [Rewards.account(db, merchant[:id], currency), -reward] if reward.positive?
        entries.reject { |_, value| value.zero? }
      end

      # What the shop would have paid by card, less what it pays.
      def fee_saved(merchant, paid:, fee:) = [Payments.fee_for(paid, merchant, method: "CARD") - fee, 0].max

      def event_payload(order, payment_id:, amount:, fee:)
        { payment_id:, order_id: order[:id], merchant_id: order[:merchant_id], method: "WALLET", amount_minor: amount,
          fee_minor: fee, currency: order[:currency] }
      end
    end

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, order_id:, wallet_id:, reward: 0, expected: nil)
      params = { order_id:, wallet_id: }
      # Only when used, so keys from before rewards existed still replay.
      params[:reward] = reward unless reward.zero?
      risk = Risk.check(operation: "wallet_payment", actor:, key:, order_id:, from_wallet_id: wallet_id)
      result = Idempotency.settle(@db, actor:, operation: OPERATION, key:, params:, refusals: REFUSALS) do
        within(order_id:, wallet_id:, reward:, expected:, risk:)
      end
      risk.record(result["payment_id"])
      result
    end

    def within(order_id:, wallet_id:, reward: 0, expected: nil, risk: Risk::Unchecked)
      order = Orders.lock_for_payment!(@db, order_id, expected:) { Wallet.find!(@db, wallet_id)[:owner_id] }
      risk.enforce!(@db, order_id: order[:id], **order.slice(:amount, :currency, :merchant_id))
      pay(order, wallet_id, reward).tap { KeptBack.paid(@db, order_id) if risk.review!(@db) }
    end

    private

    def pay(order, wallet_id, reward)
      raise InvalidRequest, "wallet payments support CAPTURE orders only until holds land" unless order[:intent] == "CAPTURE"

      merchant = Merchants.lock_payable!(@db, order[:merchant_id])
      wallet, = Wallet.lock_for_movement!(@db, [wallet_id], order[:currency])
      amount = Orders.due(order)
      currency = order[:currency]
      raise InvalidRequest, "prepaid money covers this order; pay with that" if amount.zero?
      raise Rewards::InvalidRequest, "a reward cannot cover more than the order" if reward > amount

      visit = Rewards.visit!(@db, order:, merchant:, buyer_id: wallet[:owner_id], use: reward)
      paid = amount - reward
      fee = Payments.fee_for(paid, merchant, method: "WALLET")
      payment_id = Jwallet::Shared::Ids.fresh

      # The order is locked and CREATED, so completing it first cannot fail
      # later; the payment row and its event go in the journal's statement.
      Orders.complete!(@db, order[:id], payment_id:)
      payload = WalletPayment.event_payload(order, payment_id:, amount:, fee:)
      payload[:reward_minor] = reward if reward.positive?
      entries = WalletPayment.entries(@db, wallet:, merchant:, currency:, paid:, reward:, fee:)
      journal_id = Ledger.post(@db, kind: "wallet_payment", reference_type: "payments.payment", reference_id: payment_id,
                                    currency:, entries:) do |id|
        [@db[TABLE].insert_sql(id: payment_id, order_id: order[:id], method: "WALLET", wallet_id: wallet[:id], amount:, fee:,
                               reward_amount: reward, currency:, status: "SUCCEEDED", journal_id: id),
         Jwallet::Shared::Outbox.insert_sql(@db, topic: EVENTS_TOPIC, partition_key: order[:id],
                                                 event_type: "payment.succeeded", payload:)]
      end
      { "payment_id" => payment_id, "journal_id" => journal_id, "order_id" => order[:id], "fee_minor" => fee,
        **record_visit(visit, payment_id, merchant, paid:, fee:) }
    end

    def record_visit(visit, payment_id, merchant, paid:, fee:)
      return {} unless visit

      { "reward" => visit.record!(payment_id:, paid:, fee_saved: WalletPayment.fee_saved(merchant, paid:, fee:)) }
    end
  end
end
