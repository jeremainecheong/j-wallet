# frozen_string_literal: true

module Identity
  # J-Wallet's decision about a buyer, from the evidence alone: VERIFIED when
  # a check passed for the current profile, BASIC with a profile, otherwise
  # UNVERIFIED. Stored in buyer_tiers so money paths read one row.
  module Decision
    module_function

    # Must run inside a transaction. Returns the tier.
    def decide!(db, buyer_id)
      Jwallet::Shared::Db.require_transaction!(db)
      tier, check_id = evaluate(db, buyer_id)
      current = db[TIERS].where(buyer_id:).for_update.first
      return tier if current && current[:tier] == tier && current[:check_id] == check_id

      db[TIERS].insert_conflict(target: :buyer_id, update: { tier:, check_id:, decided_at: Sequel::CURRENT_TIMESTAMP })
               .insert(buyer_id:, tier:, check_id:)
      previous = current ? current[:tier] : "UNVERIFIED"
      Identity.emit(db, buyer_id, "buyer.tier_changed", tier:, previous_tier: previous, check_id:) if previous != tier
      tier
    end

    def evaluate(db, buyer_id)
      profile = db[PROFILES].where(buyer_id:).first
      return ["UNVERIFIED", nil] unless profile

      check_id = db[CHECKS].where(buyer_id:, profile_version: profile[:version], status: "VERIFIED")
                           .order(Sequel.desc(:updated_at)).get(:id)
      check_id ? ["VERIFIED", check_id] : ["BASIC", nil]
    end
  end
end
