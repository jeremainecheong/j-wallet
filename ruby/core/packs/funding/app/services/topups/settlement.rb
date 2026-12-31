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
      return BankTopups::Settlement.cleared(db, topup, attempt, capture) if topup[:method] == "BANK"

      wallet = Wallet.find!(db, topup[:wallet_id])
      amount = capture.fetch(:amount_minor)
      journal_id = Ledger.post(db, kind: "card_topup", reference_type: "wallet.topup", reference_id: topup[:id],
                                   currency: topup[:currency],
                                   entries: [[Ledger.platform_account(db, "stripe_pending", topup[:currency]), -amount],
                                             [wallet[:ledger_account_id], amount]])
      db[TABLE].where(id: topup[:id]).update(status: "SUCCEEDED", journal_id:, completed_at: Sequel::CURRENT_TIMESTAMP)
      Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: wallet[:id], event_type: "wallet.topped_up",
                                         payload: { topup_id: topup[:id], wallet_id: wallet[:id], amount_minor: amount,
                                                    currency: topup[:currency], payment_attempt_id: attempt[:id],
                                                    method: topup[:method] })
      Wallet::Owed.collect(db, wallet)
    end

    # A bank payment is on its way (card payments never report this).
    def processing(db, attempt)
      topup = lock(db, attempt)
      return unless topup[:status] == "PENDING" && topup[:method] == "BANK" && topup[:accepted_at].nil?

      BankTopups::Settlement.accepted(db, topup)
    end

    def failed(db, attempt)
      topup = lock(db, attempt)
      return unless topup[:status] == "PENDING"
      return BankTopups::Settlement.bounced(db, topup, attempt) if topup[:accepted_at]

      db[TABLE].where(id: topup[:id]).update(status: "FAILED", completed_at: Sequel::CURRENT_TIMESTAMP)
      stop_automatic(db, topup, attempt) if topup[:auto] && topup[:method] == "CARD"
    end

    # The card said no and its owner was not here to see it. Trying it again
    # every day would only get it blocked, so the rule waits for them.
    def stop_automatic(db, topup, attempt)
      return if AutoTopups.pause(db, topup[:wallet_id], "card_declined").zero?

      owner = BuyerAccounts.find_row!(db, attempt[:buyer_id])
      BuyerAccounts.notify(db, owner, "auto_top_up_stopped", topup[:id], amount_minor: topup[:amount], currency: topup[:currency],
                                                                         at: Time.now.utc.iso8601)
    end
    private_class_method :stop_automatic

    # Stripe took a finished top-up back (a chargeback, or a bank payment that
    # bounced late). An unfinished one is not ready to be undone: raising makes
    # the caller come back once it is.
    def charged_back(db, attempt, amount_minor:, reason:)
      topup = lock(db, attempt)
      raise NotFound, "top-up #{topup[:id]} has not been credited yet" if topup[:status] == "PENDING"
      return unless topup[:status] == "SUCCEEDED"

      BankTopups::Settlement.charged_back(db, topup, amount_minor, reason)
    end

    def lock(db, attempt)
      Jwallet::Shared::Db.require_transaction!(db)
      db[TABLE].where(payment_attempt_id: attempt[:id]).for_update.first or
        raise NotFound, "no top-up for attempt #{attempt[:id]}"
    end
    private_class_method :lock
  end
end
