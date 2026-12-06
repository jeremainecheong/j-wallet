# frozen_string_literal: true

# Merchant money. A payment credits the merchant's pending account; phase 4
# adds release to available, reserves and payouts from here.
module Funds
  module_function

  # The merchant's pending ledger account in a currency, opened on first use.
  # Pending balances may go negative (refunds and disputes after release), so
  # the account is not non-negative. Must run inside Db.transaction.
  def merchant_pending_account(db, merchant_id, currency)
    Ledger.account_for(db, owner_type: "merchant", owner_id: merchant_id, purpose: "pending", currency:, non_negative: false)
  end

  def merchant_pending_balance(db, merchant_id, currency)
    account = db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant_id, purpose: "pending", currency:).get(:id)
    account ? Ledger.balance(db, account) : 0
  end
end
