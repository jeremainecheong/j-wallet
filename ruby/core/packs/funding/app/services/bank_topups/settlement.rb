# frozen_string_literal: true

module BankTopups
  # What each moment of a bank top-up does to the ledger. Called by
  # Topups::Settlement with the top-up locked, inside card payments'
  # transaction. With A the amount and F what was given ahead:
  #
  #   accepted      bank_in_transit -F, wallet +F
  #   cleared       stripe_pending -A, bank_in_transit +F, wallet +(A - F)
  #   bounced       bank_in_transit +F, wallet and its debt -F
  #   charged back  dispute_losses +A, wallet and its debt -A
  #
  # bank_in_transit is negative by what wallets were given ahead of banks, so
  # it equals the advances of the top-ups still on their way.
  module Settlement
    module_function

    def accepted(db, topup)
      wallet = Wallet.find!(db, topup[:wallet_id])
      advance = [Policy.new(db, wallet).instant(topup[:bank_account_id])[:instant_left], topup[:amount]].min
      if advance.positive?
        advance_journal_id = post(db, topup, "bank_topup_advance",
                                  [[in_transit(db, topup), -advance], [wallet[:ledger_account_id], advance]])
      end
      db[TABLE].where(id: topup[:id]).update(accepted_at: Sequel::CURRENT_TIMESTAMP, advanced: advance, advance_journal_id:,
                                             expected_on: Calendar.arrival(Time.now))
    end

    def cleared(db, topup, attempt, capture)
      wallet = Wallet.find!(db, topup[:wallet_id])
      amount = capture.fetch(:amount_minor)
      ahead = topup[:advanced]
      journal_id = post(db, topup, "bank_topup",
                        [[Ledger.platform_account(db, "stripe_pending", topup[:currency]), -amount],
                         [in_transit(db, topup), ahead], [wallet[:ledger_account_id], amount - ahead]])
      db[TABLE].where(id: topup[:id]).update(status: "SUCCEEDED", journal_id:, completed_at: Sequel::CURRENT_TIMESTAMP)
      publish(db, topup, "wallet.topped_up", amount_minor: amount, payment_attempt_id: attempt[:id])
      Wallet::Owed.collect(db, wallet)
    end

    def bounced(db, topup, attempt)
      wallet = Wallet.find!(db, topup[:wallet_id])
      short = 0
      if topup[:advanced].positive?
        entries, short = Wallet::Owed.take_back(db, wallet, topup[:advanced])
        return_journal_id = post(db, topup, "bank_topup_return", [[in_transit(db, topup), topup[:advanced]], *entries])
      end
      returned(db, topup, code: attempt[:failure_code], short:, return_journal_id:, completed_at: Sequel::CURRENT_TIMESTAMP)
    end

    # The platform bore the loss when the dispute was booked (cases); here the
    # wallet gives it back, or owes it.
    def charged_back(db, topup, amount, reason)
      wallet = Wallet.find!(db, topup[:wallet_id])
      entries, short = Wallet::Owed.take_back(db, wallet, amount)
      return_journal_id = post(db, topup, "topup_chargeback",
                               [[Ledger.platform_account(db, "dispute_losses", topup[:currency]), amount], *entries])
      returned(db, topup, code: reason, short:, return_journal_id:)
    end

    def returned(db, topup, code:, short:, **changes)
      code = code.to_s.empty? ? "unknown" : code.to_s
      db[TABLE].where(id: topup[:id]).update(status: "RETURNED", return_code: code, returned_at: Sequel::CURRENT_TIMESTAMP,
                                             shortfall: short, **changes)
      AutoTopups.pause(db, topup[:wallet_id], "returned")
      BankAccounts.block(db, topup[:bank_account_id], code) if topup[:bank_account_id] && Policy.final?(code)
      publish(db, topup, "wallet.topup_returned", amount_minor: topup[:amount], return_code: code, owed_minor: short,
                                                  payment_attempt_id: topup[:payment_attempt_id])
    end

    def post(db, topup, kind, entries)
      Ledger.post(db, kind:, reference_type: "wallet.topup", reference_id: topup[:id], currency: topup[:currency],
                      entries: entries.reject { |_, amount| amount.zero? })
    end

    def publish(db, topup, event_type, **payload)
      Jwallet::Shared::Outbox.append(db, topic: Topups::EVENTS_TOPIC, partition_key: topup[:wallet_id], event_type:,
                                         payload: { topup_id: topup[:id], wallet_id: topup[:wallet_id],
                                                    currency: topup[:currency], method: topup[:method], **payload })
    end

    def in_transit(db, topup) = Ledger.platform_account(db, "bank_in_transit", topup[:currency])
    private_class_method :returned, :post, :publish, :in_transit
  end
end
