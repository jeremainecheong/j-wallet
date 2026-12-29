# frozen_string_literal: true

module Payouts
  # The ledger accounts a payout posts to. Must run inside Db.transaction.
  #
  # Merchant accounts hold what J-Wallet owes the merchant (positive);
  # platform accounts stripe_available and connect_balances mirror money held
  # at Stripe (negative, as assets in this ledger's sign convention).
  module Accounts
    module_function

    # Same account the funds pack releases into (purpose "available").
    def available(db, merchant_id, currency)
      Ledger.account_for(db, owner_type: "merchant", owner_id: merchant_id, purpose: "available", currency:)
    end

    def in_transit(db, merchant_id, currency)
      Ledger.account_for(db, owner_type: "merchant", owner_id: merchant_id, purpose: "payout_in_transit", currency:)
    end

    def stripe_available(db, currency) = Ledger.platform_account(db, "stripe_available", currency)

    def fee_revenue(db, currency) = Ledger.platform_account(db, "fee_revenue", currency)

    def connect_balances(db, currency) = Ledger.platform_account(db, "connect_balances", currency)
  end
end
