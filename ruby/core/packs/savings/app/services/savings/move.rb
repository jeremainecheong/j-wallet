# frozen_string_literal: true

require "securerandom"

module Savings
  # Moves money between a wallet and one of its pots: one journal and the row
  # that says why, in the caller's transaction. Locks go wallet, pot, balances.
  class Move
    REFERENCE = "wallet.pot_move"
    JOURNALS = Hash.new("pot_deposit").merge("ROUND_UP" => "pot_round_up").freeze

    def initialize(db)
      @db = db
    end

    # Returns the journal's id, as does out_of.
    def into(wallet_id:, pot_id:, amount:, kind: "BY_HAND", purchases: nil)
      wallet, pot = lock(wallet_id, pot_id, amount.currency)
      Wallet::Limits.check_set_aside!(@db, wallet, amount)
      journal_id = post(wallet, pot, amount.amount_minor, journal: JOURNALS[kind], kind:, purchases:)
      celebrate(pot)
      journal_id
    end

    def out_of(wallet_id:, pot_id:, amount:, kind: "BY_HAND")
      wallet, pot = lock(wallet_id, pot_id, amount.currency)
      withdraw(wallet, pot, amount.amount_minor, kind)
    end

    # Returns what came back to the wallet, in minor units.
    def close(wallet_id:, pot_id:)
      pot = Savings.row!(@db, wallet_id:, pot_id:)
      return 0 if pot[:status] == "CLOSED"

      wallet, pot = lock(wallet_id, pot_id, pot[:currency])
      left = Ledger.balance(@db, pot[:ledger_account_id])
      withdraw(wallet, pot, left, "CLOSING") if left.positive?
      @db[POTS].where(id: pot_id).update(status: "CLOSED", closed_at: Sequel::CURRENT_TIMESTAMP)
      RoundUps.stop_for_pot(@db, pot_id)
      left
    end

    private

    def lock(wallet_id, pot_id, currency)
      wallet, = Wallet.lock_for_movement!(@db, [wallet_id], currency)
      [wallet, Savings.open!(Savings.row!(@db, wallet_id:, pot_id:, lock: true))]
    end

    # Money back in the wallet pays what the wallet owes first, like any other
    # money that arrives.
    def withdraw(wallet, pot, minor, kind)
      journal_id = post(wallet, pot, -minor, journal: "pot_withdrawal", kind:)
      Wallet::Owed.collect(@db, wallet)
      journal_id
    end

    def post(wallet, pot, minor, journal:, kind:, purchases: nil)
      id = SecureRandom.uuid
      entries = [[wallet[:ledger_account_id], -minor], [pot[:ledger_account_id], minor]]
      Ledger.post(@db, kind: journal, reference_type: REFERENCE, reference_id: id, currency: pot[:currency],
                       entries:) do |journal_id|
        [@db[MOVES].insert_sql(id:, pot_id: pot[:id], amount: minor, kind:, purchases:, journal_id:)]
      end
    end

    # Once per goal: the first time the pot holds it.
    def celebrate(pot)
      return if pot[:goal].nil? || pot[:goal_reached_at] || Ledger.balance(@db, pot[:ledger_account_id]) < pot[:goal]

      @db[POTS].where(id: pot[:id]).update(goal_reached_at: Sequel::CURRENT_TIMESTAMP)
      Jwallet::Shared::Outbox.append(@db, topic: Wallet::EVENTS_TOPIC, partition_key: pot[:wallet_id],
                                          event_type: "wallet.pot.goal_reached",
                                          payload: { pot_id: pot[:id], wallet_id: pot[:wallet_id], goal_minor: pot[:goal],
                                                     currency: pot[:currency] })
    end
  end
end
