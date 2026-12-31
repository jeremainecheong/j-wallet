# frozen_string_literal: true

require "securerandom"

module Payments
  # Settles card attempts that pay one merchant order in full, or all of it
  # that the buyer's reward did not cover. Called by the state machine inside
  # its transaction, once per attempt outcome.
  #
  # Lock order matches the rest of core: attempt (already held) -> order
  # (exclusive) -> merchant -> reward member (exclusive) -> ledger balances.
  module CardCapture
    module_function

    # The money is at Stripe now, so this records it whatever happened to the
    # merchant meanwhile: one journal (platform stripe_pending -> merchant
    # pending less the fee -> fee revenue), the payment row, the order's
    # completion and the outbox event.
    def captured(db, attempt, capture)
      order = db[Orders::TABLE].where(id: attempt[:order_id]).for_update.first
      merchant = Merchants.find!(db, order[:merchant_id])
      amount = capture.fetch(:amount_minor)
      currency = attempt[:currency]
      fee = Payments.fee_for(amount, merchant, method: "CARD")
      reward = attempt[:reward_amount]
      visit = Rewards.visit!(db, order:, merchant:, buyer_id: attempt[:buyer_id], held: reward)
      payment_id = Jwallet::Shared::Ids.fresh

      journal_id = Ledger.post(db, kind: "card_capture", reference_type: "payments.payment", reference_id: payment_id,
                                   currency:, entries: entries(db, merchant[:id], amount, fee, currency))
      db[Payments::TABLE].insert(id: payment_id, order_id: order[:id], method: "CARD", payment_attempt_id: attempt[:id],
                                 stripe_payment_intent_id: capture[:payment_intent_id],
                                 stripe_charge_id: capture[:stripe_charge_id], amount:, fee:, currency:,
                                 status: "SUCCEEDED", journal_id:)
      pay_with_reward(db, order, reward) if reward.positive?
      Orders.complete!(db, order[:id], payment_id:)
      visit&.record!(payment_id:, paid: amount, fee_saved: 0)
      succeeded(db, attempt, merchant[:id], payment_id:, fee_minor: fee, source: capture[:source])
    end

    # As with a balance, the amount includes what the reward covered.
    def succeeded(db, attempt, merchant_id, **details)
      amount, reward = attempt.values_at(:amount, :reward_amount)
      details[:reward_minor] = reward if reward.positive?
      emit(db, "payment.succeeded", attempt, merchant_id, amount_minor: amount + reward, **details)
    end

    # The reward's part is a payment of its own, so the card's is always what
    # Stripe charged. No fee is charged on it.
    def pay_with_reward(db, order, amount)
      id = Jwallet::Shared::Ids.fresh
      merchant_id, currency = order.values_at(:merchant_id, :currency)
      Ledger.post(db, kind: "payment_from_reward", reference_type: "payments.payment", reference_id: id, currency:,
                      entries: [[Rewards.account(db, merchant_id, currency), -amount],
                                [Funds.merchant_pending_account(db, merchant_id, currency), amount]]) do |journal_id|
        [db[Payments::TABLE].insert_sql(id:, order_id: order[:id], method: "REWARD", amount:, reward_amount: amount, fee: 0,
                                        currency:, status: "SUCCEEDED", journal_id:)]
      end
    end

    def authorized(db, attempt)
      emit(db, "payment.authorized", attempt, Orders.merchant_id_of(db, attempt[:order_id]),
           amount_minor: attempt[:amount_capturable])
    end

    # A declined or canceled card frees the order for another try, unless the
    # merchant asked to void the authorization, which voids the order.
    def failed(db, attempt)
      voided = attempt[:status] == "CANCELED" &&
               [attempt[:previous_status], attempt[:unknown_from]].include?("CANCEL_REQUESTED")
      if voided
        Orders.void!(db, attempt[:order_id], reason: "authorization_released")
      else
        Orders.reopen!(db, attempt[:order_id])
      end
      give_back_reward(db, attempt) if attempt[:reward_amount].positive?
      emit(db, voided ? "payment.voided" : "payment.failed", attempt, Orders.merchant_id_of(db, attempt[:order_id]),
           status: attempt[:status], failure_code: attempt[:failure_code])
    end

    def give_back_reward(db, attempt)
      Rewards.release!(db, merchant_id: Orders.merchant_id_of(db, attempt[:order_id]), amount: attempt[:reward_amount],
                           **attempt.slice(:buyer_id, :currency))
    end

    # Buyer's card money arrives in the platform's Stripe pending balance; the
    # merchant is owed it less the fee, and the platform keeps the fee. Zero
    # legs are left out (a posting is never zero).
    def entries(db, merchant_id, amount, fee, currency)
      [
        [Ledger.platform_account(db, "stripe_pending", currency), -amount],
        [Funds.merchant_pending_account(db, merchant_id, currency), amount - fee],
        [Ledger.platform_account(db, "fee_revenue", currency), fee]
      ].reject { |_, value| value.zero? }
    end

    def emit(db, event_type, attempt, merchant_id, **details)
      Jwallet::Shared::Outbox.append(db, topic: Payments::EVENTS_TOPIC, partition_key: attempt[:order_id], event_type:,
                                         payload: { payment_attempt_id: attempt[:id], order_id: attempt[:order_id],
                                                    merchant_id:, method: "CARD", currency: attempt[:currency],
                                                    payment_intent_id: attempt[:stripe_payment_intent_id], **details })
    end
  end
end
