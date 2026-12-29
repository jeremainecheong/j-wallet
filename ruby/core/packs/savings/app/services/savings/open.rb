# frozen_string_literal: true

require "securerandom"

module Savings
  # Opens a pot and its ledger account, in the caller's transaction.
  class Open
    def initialize(db)
      @db = db
    end

    def call(wallet_id:, name:, goal:, target_on:)
      wallet = Wallet.find!(@db, wallet_id)
      Wallet.lock_for_movement!(@db, [wallet_id], wallet[:currency])
      if @db[POTS].where(wallet_id:, status: "OPEN").count >= MAX_POTS
        raise TooMany, "You can have up to #{MAX_POTS} pots. Close one you no longer need"
      end

      id = SecureRandom.uuid
      account = Ledger.open_account(@db, owner_type: "wallet", owner_id: id, purpose: "pot", currency: wallet[:currency])
      @db[POTS].insert(id:, wallet_id:, ledger_account_id: account, name:, goal:, target_on:, currency: wallet[:currency])
      id
    end
  end
end
