# frozen_string_literal: true

require "securerandom"

module Payments
  # Settles card attempts that pay one merchant order in full. Called by the
  # state machine inside its transaction, once per attempt outcome.
  #
  # Lock order matches the rest of core: attempt (already held) -> order
  # (exclusive) -> merchant -> ledger balances.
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
      payment_id = SecureRandom.uuid

      journal_id = Ledger.post(db, kind: "card_capture", reference_type: "payments.payment", reference_id: payment_id,
                                   currency:, entries: entries(db, merchant[:id], amount, fee, currency))
      db[Payments::TABLE].insert(id: payment_id, order_id: order[:id], method: "CARD", payment_attempt_id: attempt[:id],
                                 stripe_payment_intent_id: capture[:payment_intent_id],
                                 stripe_charge_id: capture[:stripe_charge_id], amount:, fee:, currency:,
                                 status: "SUCCEEDED", journal_id:)
      Orders.complete!(db, order[:id], payment_id:)
      emit(db, "payment.succeeded", attempt, merchant[:id], payment_id:, amount_minor: amount, fee_minor: fee,
                                                            source: capture[:source])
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
      emit(db, voided ? "payment.voided" : "payment.failed", attempt, Orders.merchant_id_of(db, attempt[:order_id]),
           status: attempt[:status], failure_code: attempt[:failure_code])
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
