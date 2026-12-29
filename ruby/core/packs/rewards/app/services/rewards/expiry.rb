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

      @db[MEMBERS].where(DUE).order(:expires_at).limit(limit).select_map(:id).count { expire(it) }
    end

    private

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
