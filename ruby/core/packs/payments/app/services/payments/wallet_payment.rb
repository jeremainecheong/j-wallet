# frozen_string_literal: true

require "securerandom"

module Payments
  # Pays an order from a wallet in one transaction: one journal moving the
  # amount from the wallet to the merchant's pending account and the platform
  # fee to fee revenue, the payment row, the order's completion and the
  # outbox events.
  #
  # Locks are taken in one fixed order across all of core, so no two
  # transactions can wait on each other in a cycle:
  #   order (exclusive) -> merchant (shared) -> wallets (shared, by id)
  #   -> ledger balances (exclusive, by ledger account id)
  class WalletPayment
    OPERATION = "payments.wallet"

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, order_id:, wallet_id:)
      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params: { order_id:, wallet_id: }) do
          pay(Orders.lock_for_payment!(@db, order_id), wallet_id)
        end
      end
    end

    private

    def pay(order, wallet_id)
      raise InvalidRequest, "wallet payments support CAPTURE orders only until holds land" unless order[:intent] == "CAPTURE"

      merchant = Merchants.lock_active!(@db, order[:merchant_id])
      wallet, = Wallet.lock_for_movement!(@db, [wallet_id], order[:currency])
      amount = order[:amount]
      currency = order[:currency]
      fee = Payments.fee_for(amount, merchant[:fee_bps])
      payment_id = SecureRandom.uuid

      journal_id = Ledger.post(@db, kind: "wallet_payment", reference_type: "payments.payment", reference_id: payment_id,
                                    currency:, entries: entries(wallet, merchant, amount, fee, currency))
      @db[TABLE].insert(id: payment_id, order_id: order[:id], method: "WALLET", wallet_id: wallet[:id], amount:, fee:,
                        currency:, status: "SUCCEEDED", journal_id:)
      Orders.complete!(@db, order[:id], payment_id:)
      Jwallet::Shared::Outbox.append(@db, topic: EVENTS_TOPIC, partition_key: order[:id], event_type: "payment.succeeded",
                                          payload: { payment_id:, order_id: order[:id], merchant_id: merchant[:id], method: "WALLET",
                                                     amount_minor: amount, fee_minor: fee, currency: })
      { "payment_id" => payment_id, "journal_id" => journal_id, "order_id" => order[:id], "fee_minor" => fee }
    end

    # Buyer pays the full amount; the merchant gets it less the fee, and the
    # platform keeps the fee. Zero legs are left out (a ledger posting is
    # never zero).
    def entries(wallet, merchant, amount, fee, currency)
      [
        [wallet[:ledger_account_id], -amount],
        [Funds.merchant_pending_account(@db, merchant[:id], currency), amount - fee],
        [Ledger.platform_account(@db, "fee_revenue", currency), fee]
      ].reject { |_, value| value.zero? }
    end
  end
end
