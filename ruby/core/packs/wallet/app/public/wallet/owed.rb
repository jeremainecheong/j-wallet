# frozen_string_literal: true

module Wallet
  # What a wallet owes J-Wallet, because a top-up was taken back after the
  # money was spent. A wallet never goes below zero: what it cannot give back
  # goes to its "owed" ledger account (negative by what is owed), and the next
  # money to arrive pays that first.
  #
  # wallet.debts repeats the total in one row, whose lock orders everything
  # that changes a debt.
  module Owed
    DEBTS = Sequel[:wallet][:debts]

    module_function

    # What the wallet owes, in minor units.
    def amount(db, wallet_id) = db[DEBTS].where(wallet_id:).get(:amount).to_i

    # Takes amount back from the wallet: what it holds, and the rest as debt.
    # Returns [ledger entries, what became debt] for the caller's journal,
    # which must be posted in the same transaction.
    def take_back(db, wallet, amount)
      Jwallet::Shared::Db.require_transaction!(db)
      taken = amount.clamp(0, Ledger.balance(db, wallet[:ledger_account_id]))
      short = amount - taken
      borrow(db, wallet, short) if short.positive?
      entries = [[wallet[:ledger_account_id], -taken], [account(db, wallet), -short]].reject { |_, value| value.zero? }
      [entries, short]
    end

    # Pays what is owed from the wallet's balance, as far as it goes. Returns
    # what was collected. Runs in the caller's transaction.
    def collect(db, wallet)
      Jwallet::Shared::Db.require_transaction!(db)
      owed = db[DEBTS].where(wallet_id: wallet[:id]).for_update.get(:amount).to_i
      return 0 if owed.zero?

      paid = owed.clamp(0, Ledger.balance(db, wallet[:ledger_account_id]))
      return 0 if paid.zero?

      Ledger.post(db, kind: "owed_repayment", reference_type: "wallet.debt", reference_id: wallet[:id],
                      currency: wallet[:currency],
                      entries: [[wallet[:ledger_account_id], -paid], [account(db, wallet), paid]])
      db[DEBTS].where(wallet_id: wallet[:id]).update(amount: owed - paid, updated_at: Sequel::CURRENT_TIMESTAMP)
      paid
    end

    # Collects from every wallet that owes and now holds money, each in its
    # own transaction: refunds and money from friends do not pay a debt by
    # themselves. Returns how many wallets paid something.
    def collect_all(db, limit: 500)
      wallets = db[DEBTS].join(WALLETS, id: :wallet_id)
                         .join(Ledger::BALANCES, ledger_account_id: Sequel[:wallets][:ledger_account_id])
                         .exclude(Sequel[:debts][:amount] => 0).exclude(Sequel[:balances][:amount] => 0)
                         .order(:since).limit(limit).select_map(Sequel[:wallets][:id])
      wallets.count do |id|
        Jwallet::Shared::Db.transaction(db) { collect(db, Wallet.find!(db, id)) }.positive?
      end
    end

    def borrow(db, wallet, short)
      # A wallet that owes again starts a new debt, not an old one.
      since = Sequel.case([[{ Sequel[:debts][:amount] => 0 }, Sequel::CURRENT_TIMESTAMP]], Sequel[:debts][:since])
      db[DEBTS].insert_conflict(target: :wallet_id, update: { amount: Sequel[:debts][:amount] + short, since:,
                                                              updated_at: Sequel::CURRENT_TIMESTAMP })
               .insert(wallet_id: wallet[:id], amount: short, currency: wallet[:currency])
    end

    def account(db, wallet)
      Ledger.account_for(db, owner_type: "wallet", owner_id: wallet[:id], purpose: "owed", currency: wallet[:currency],
                             non_negative: false)
    end
    private_class_method :borrow, :account
  end
end
