# frozen_string_literal: true

require "securerandom"

module Wallet
  # Credits a wallet from the platform's test_funding account. This stands in
  # for card top-ups until phase 3 adds them through Stripe.
  class TestFunding
    OPERATION = "wallet.fund_for_test"

    def initialize(db)
      @db = db
    end

    def call(actor:, key:, wallet_id:, amount:)
      raise InvalidRequest, "amount must be positive" unless amount.positive?

      params = { wallet_id:, amount_minor: amount.amount_minor, currency: amount.currency }
      Jwallet::Shared::Db.transaction(@db) do
        Idempotency.run(@db, actor:, operation: OPERATION, key:, params:) do
          wallet = Wallet.find!(@db, wallet_id)
          unless wallet[:currency] == amount.currency
            raise InvalidRequest,
                  "wallet holds #{wallet[:currency]}, not #{amount.currency}"
          end

          source = Ledger.platform_account(@db, "test_funding", amount.currency)
          entries = [[source, -amount.amount_minor], [wallet[:ledger_account_id], amount.amount_minor]]
          journal_id = Ledger.post(@db, kind: "test_funding", reference_type: OPERATION, reference_id: SecureRandom.uuid,
                                        currency: amount.currency, entries:)
          { "journal_id" => journal_id }
        end
      end
    end
  end
end
