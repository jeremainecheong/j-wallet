# frozen_string_literal: true

require "securerandom"

module FundingPlans
  # The ledger side of a plan. Each leg is paid by its own journal and
  # payments row, so the card leg books exactly like a plain card capture
  # (and reconciles against its Stripe charge) and the wallet leg like a
  # wallet payment. The platform fee is the fee on the whole order, split so
  # the card leg carries the fee on its own amount and the wallet leg the rest.
  module Books
    HELD = "held"

    # What a leg pays for: the plan, its order and the merchant being paid.
    Sale = Data.define(:plan, :order, :merchant)

    module_function

    # The wallet's hold account: money claimed by an executing plan, no longer
    # spendable but not yet the merchant's. Opened on first use.
    def held_account(db, wallet)
      Ledger.account_for(db, owner_type: "wallet", owner_id: wallet[:id], purpose: HELD, currency: wallet[:currency])
    end

    def fees(plan, merchant)
      Payments.split_fees(card_amount: plan[:card_amount], wallet_amount: plan[:wallet_amount], merchant:)
    end

    # Moves the wallet leg from spendable to held. Raises
    # Ledger::InsufficientFunds if the balance no longer covers it.
    def hold!(db, plan, wallet)
      move = [[wallet[:ledger_account_id], -plan[:wallet_amount]], [held_account(db, wallet), plan[:wallet_amount]]]
      post(db, "wallet_hold", "orders.funding_plan", plan[:id], currency: plan[:currency], entries: move)
    end

    def release!(db, plan, wallet)
      move = [[held_account(db, wallet), -plan[:wallet_amount]], [wallet[:ledger_account_id], plan[:wallet_amount]]]
      post(db, "wallet_hold_release", "orders.funding_plan", plan[:id], currency: plan[:currency], entries: move)
    end

    # Pays the merchant the wallet leg, from the hold (split plans) or
    # straight from the wallet (wallet-only plans). Returns the payment id.
    def pay_wallet_leg!(db, sale, wallet, fee:, source_account:)
      pay_leg!(db, sale, method: "WALLET", amount: sale.plan[:wallet_amount], fee:, source_account:,
                         kind: "wallet_payment", row: { wallet_id: wallet[:id] })
    end

    # Pays the merchant the card leg from the platform's Stripe balance, as a
    # plain card capture would. Returns the payment id.
    def pay_card_leg!(db, sale, attempt, capture, fee:)
      row = { payment_attempt_id: attempt[:id], stripe_payment_intent_id: capture[:payment_intent_id],
              stripe_charge_id: capture[:stripe_charge_id] }
      pay_leg!(db, sale, method: "CARD", amount: sale.plan[:card_amount], fee:, kind: "card_capture", row:,
                         source_account: Ledger.platform_account(db, "stripe_pending", sale.plan[:currency]))
    end

    # The buyer earns the shop's reward on all of the order, once.
    def record_visit!(visit, sale, payment_id, fees)
      paid = sale.order[:amount]
      by_card = Payments.fee_for(paid, sale.merchant, method: "CARD")
      visit&.record!(payment_id:, paid:, fee_saved: [by_card - fees.values.sum, 0].max)
    end

    def pay_leg!(db, sale, method:, amount:, fee:, source_account:, kind:, row:)
      plan, order, merchant = sale.deconstruct
      payment_id = SecureRandom.uuid
      currency = plan[:currency]
      entries = [
        [source_account, -amount],
        [Funds.merchant_pending_account(db, merchant[:id], currency), amount - fee],
        [Ledger.platform_account(db, "fee_revenue", currency), fee]
      ].reject { |_, value| value.zero? }
      journal_id = post(db, kind, "payments.payment", payment_id, currency:, entries:)
      db[Payments::TABLE].insert(id: payment_id, order_id: order[:id], method:, amount:, fee:, currency:,
                                 status: "SUCCEEDED", journal_id:, funding_plan_id: plan[:id], **row)
      Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: order[:id], event_type: "payment.succeeded",
                                         payload: { payment_id:, order_id: order[:id], merchant_id: merchant[:id], method:,
                                                    funding_plan_id: plan[:id], amount_minor: amount, fee_minor: fee, currency: })
      payment_id
    end

    def post(db, kind, reference_type, reference_id, currency:, entries:)
      Ledger.post(db, kind:, reference_type:, reference_id:, currency:, entries:)
    end
    private_class_method :pay_leg!, :post
  end
end
