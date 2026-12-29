# frozen_string_literal: true

module Rewards
  # One buyer at one shop: their stamps and credit. Every change happens under
  # an exclusive lock on the row, so two payments or refunds of one buyer at
  # one shop queue and none works from an old count.
  module Members
    GRACE_DAYS = 30

    module_function

    def lock!(db, merchant_id, buyer_id, currency)
      Jwallet::Shared::Db.require_transaction!(db)
      who = { merchant_id:, buyer_id:, currency: }
      db[MEMBERS].where(who).for_update.first || begin
        db[MEMBERS].insert_conflict.insert(who)
        db[MEMBERS].where(who).for_update.first
      end
    end

    def lock_by_id!(db, id)
      Jwallet::Shared::Db.require_transaction!(db)
      db[MEMBERS].where(id:).for_update.first
    end

    # What must be set aside for this much credit: nothing while it is owed.
    def backing(credit) = [credit, 0].max

    # The money stays in the rewards account: it is only no longer spendable.
    def hold!(db, member, amount)
      raise Changed, "the reward is no longer available" if amount > backing(member[:credit])

      db[MEMBERS].where(id: member[:id]).update(credit: member[:credit] - amount, held: member[:held] + amount)
    end

    # A refund may have taken credit below zero meanwhile: then part of what
    # comes back belongs to the shop again.
    def release!(db, member, amount)
      credit = member[:credit] + amount
      write = db[MEMBERS].where(id: member[:id]).update_sql(credit:, held: member[:held] - amount, expires_at: grace)
      owed = backing(credit) - backing(member[:credit]) - amount
      return db.run(write) if owed.zero?

      post(db, member, kind: "reward_taken_back", amount: owed) { write }
    end

    # A reward that comes back is worth having only with time to use it.
    def grace = Sequel.lit("GREATEST(expires_at, now() + ?::INTERVAL)", "#{GRACE_DAYS} days")

    # Moves amount from the shop's pending balance to its rewards account, or
    # back when negative. The block's statements are written with the journal.
    def post(db, member, kind:, amount:, reference_type: "rewards.member", reference_id: member[:id], &)
      merchant_id, currency = member.values_at(:merchant_id, :currency)
      Ledger.post(db, kind:, reference_type:, reference_id:, currency:,
                      entries: [[Funds.merchant_pending_account(db, merchant_id, currency), -amount],
                                [Rewards.account(db, merchant_id, currency), amount]], &)
    end
  end
end
