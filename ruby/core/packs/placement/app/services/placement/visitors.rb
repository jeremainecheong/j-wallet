# frozen_string_literal: true

module Placement
  # A wallet's stand-in on a cluster that is not its home: the same id and
  # owner, and an account that is empty but for the length of one payment or
  # refund. Payments and refunds there find a wallet like any other.
  module Visitors
    WALLETS = Wallet::WALLETS

    module_function

    # Inside a transaction on `there`. Returns {wallet id => ledger account id}.
    def open!(there, home, wallet_ids)
      known = there[WALLETS].where(id: wallet_ids).select_hash(:id, :ledger_account_id)
      missing = wallet_ids - known.keys
      return known if missing.empty?

      home[WALLETS].where(id: missing).order(:id).select(:id, :owner_id, :currency).each do |wallet|
        account = Ledger.account_for(there, owner_type: "wallet", owner_id: wallet[:id], purpose: "available",
                                            currency: wallet[:currency])
        there[WALLETS].insert_conflict(target: :id).insert(**wallet, ledger_account_id: account)
        known[wallet[:id]] = account
      end
      known
    end
  end
end
