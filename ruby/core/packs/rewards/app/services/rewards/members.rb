# frozen_string_literal: true

module Rewards
  # One buyer at one shop: their stamps and credit. Every change happens under
  # an exclusive lock on the row, so two payments or refunds of one buyer at
  # one shop queue and none works from an old count.
  module Members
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
