# frozen_string_literal: true

module Rewards
  # Ends stamps and credit that ran out, and gives the money set aside for
  # them back to the shop. One transaction per member. Until this has run, a
  # reward can still be used: the buyer gets the benefit of the delay.
  class Expiry
    DUE = Sequel.lit("expires_at <= now() AND (credit != 0 OR stamps != 0)")

    def initialize(db)
      @db = db
    end

    def call(limit)
      raise InvalidRequest, "limit must be between 1 and 1000" unless limit.between?(1, 1000)

      forget_unclaimed(limit)
      due = @db[MEMBERS].where(DUE).exclude(merchant_id: Merchants.elsewhere(@db))
      due.order(:expires_at).limit(limit).select_map(:id).count { expire(it) }
    end

    private

    # Nobody claimed these in time, so the address left for them goes too.
    def forget_unclaimed(limit)
      late = @db[VISITS].where(member_id: nil).where(Sequel.lit("claim_until <= now()")).limit(limit).select(:payment_id)
      @db[VISITS].where(payment_id: late).update(claim_until: nil, claim_email: nil)
    end

    def expire(id)
      Jwallet::Shared::Db.transaction(@db) do
        member = @db[MEMBERS].where(id:).where(DUE).for_update.first or next false # came back in the meantime
        write = @db[MEMBERS].where(id:).update_sql(credit: 0, stamps: 0, expired: Sequel[:expired] + member[:credit],
                                                   reset_at: Sequel::CURRENT_TIMESTAMP)
        left = Members.backing(member[:credit])
        if left.zero?
          @db.run(write)
        else
          Members.post(@db, member, kind: "reward_expired", amount: -left) { write }
        end
        true
      end
    end
  end
end
