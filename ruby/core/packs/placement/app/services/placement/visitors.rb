# frozen_string_literal: true

module Placement
  # A wallet's stand-in on a cluster that is not its home: the same id and
  # owner, and an account that is empty but for the length of one payment or
  # refund. Payments and refunds there find a wallet like any other. A row in
  # TABLE says which cluster the real one is on.
  module Visitors
    WALLETS = Wallet::WALLETS
    TABLE = Sequel[:placement][:visitors]

    module_function

    # Inside a transaction on `there`. from: a cluster that knows the wallets,
    # because they live there or have been there. Returns {wallet id => ledger account id}.
    def open!(there, from, wallet_ids)
      known = there[WALLETS].where(id: wallet_ids).select_hash(:id, :ledger_account_id)
      missing = wallet_ids - known.keys
      return known if missing.empty?

      real = from.db[TABLE].where(wallet_id: missing).select_hash(:wallet_id, :cluster)
      from.db[WALLETS].where(id: missing).order(:id).select(:id, :owner_id, :currency).each do |wallet|
        account = Ledger.account_for(there, owner_type: "wallet", owner_id: wallet[:id], purpose: "available",
                                            currency: wallet[:currency])
        there[WALLETS].insert_conflict(target: :id).insert(**wallet, ledger_account_id: account)
        cluster = real.fetch(wallet[:id], from.name)
        there[TABLE].insert_conflict(target: :wallet_id).insert(wallet_id: wallet[:id], cluster:)
        known[wallet[:id]] = account
      end
      known
    end

    # The name of the cluster a wallet lives on, when it only visits this one.
    def lives_on(db, wallet_id) = db[TABLE].where(wallet_id:).get(:cluster)
  end
end
