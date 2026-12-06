# frozen_string_literal: true

module Topups
  # Registered with Payments::CardPayments as the "topup" handler; runs inside
  # card payments' transaction, once per attempt.
  module Settlement
    module_function

    # Credits the wallet with what Stripe captured. The wallet is credited
    # even if it was frozen meanwhile: the money has arrived and belongs to
    # the buyer; a freeze stops spending, not receiving.
    def captured(db, attempt, capture)
      topup = lock(db, attempt)
      return unless topup[:status] == "PENDING"

      wallet = Wallet.find!(db, topup[:wallet_id])
      amount = capture.fetch(:amount_minor)
      journal_id = Ledger.post(db, kind: "card_topup", reference_type: "wallet.topup", reference_id: topup[:id],
                                   currency: topup[:currency],
                                   entries: [[Ledger.platform_account(db, "stripe_pending", topup[:currency]), -amount],
                                             [wallet[:ledger_account_id], amount]])
      db[TABLE].where(id: topup[:id]).update(status: "SUCCEEDED", journal_id:, completed_at: Sequel::CURRENT_TIMESTAMP)
      Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: wallet[:id], event_type: "wallet.topped_up",
                                         payload: { topup_id: topup[:id], wallet_id: wallet[:id], amount_minor: amount,
                                                    currency: topup[:currency], payment_attempt_id: attempt[:id] })
    end

    def failed(db, attempt)
      topup = lock(db, attempt)
      return unless topup[:status] == "PENDING"

      db[TABLE].where(id: topup[:id]).update(status: "FAILED", completed_at: Sequel::CURRENT_TIMESTAMP)
    end

    def lock(db, attempt)
      Jwallet::Shared::Db.require_transaction!(db)
      db[TABLE].where(payment_attempt_id: attempt[:id]).for_update.first or
        raise NotFound, "no top-up for attempt #{attempt[:id]}"
    end
    private_class_method :lock
  end
end
