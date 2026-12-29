# frozen_string_literal: true

module PersonalData
  # Accounts on their way out: asked for, taken back, or due.
  class Schedule
    LIMIT = 100

    def initialize(db)
      @db = db
    end

    def add(buyer_id)
      Jwallet::Shared::Db.transaction(@db) do
        account = BuyerAccounts.lock!(@db, buyer_id)
        next if scheduled(buyer_id).any?

        blockers = Blockers.of(@db, buyer_id)
        raise NotYet, blockers if blockers.any?

        id = SecureRandom.uuid
        @db[DELETIONS].insert(id:, buyer_id:, due_at: Sequel.lit("now() + ?::INTERVAL", GRACE))
        record("asked", buyer_id)
        BuyerAccounts.notify(@db, account, "deletion_scheduled", id, due_at: due(id).iso8601)
      end
    end

    def cancel(buyer_id)
      Jwallet::Shared::Db.transaction(@db) do
        account = BuyerAccounts.lock!(@db, buyer_id)
        id = scheduled(buyer_id).get(:id) or next
        scheduled(buyer_id).update(status: "CANCELLED", ended_at: Sequel::CURRENT_TIMESTAMP)
        record("cancelled", buyer_id)
        BuyerAccounts.notify(@db, account, "deletion_cancelled", id)
      end
    end

    # One transaction for each account, so one that fails does not stop the
    # others. Returns the errors.
    def run_due
      due = @db[DELETIONS].where(status: "SCHEDULED").where { due_at <= Sequel.function(:now) }.order(:due_at).limit(LIMIT)
      due.select_map(:buyer_id).filter_map do |buyer_id|
        Jwallet::Shared::Db.transaction(@db) { delete_or_hold(buyer_id) }
        nil
      rescue StandardError => e
        e
      end
    end

    private

    def delete_or_hold(buyer_id)
      account = BuyerAccounts.lock!(@db, buyer_id)
      deletion = scheduled(buyer_id).where { due_at <= Sequel.function(:now) }.for_update.first or return # taken back
      blockers = Blockers.of(@db, buyer_id)
      return hold(account, deletion, blockers) if blockers.any?

      Erasure.new(@db, account).call
      @db[DELETIONS].where(id: deletion[:id]).update(status: "DONE", ended_at: Sequel::CURRENT_TIMESTAMP, held_by: nil,
                                                     stripe_customer_id: account[:stripe_customer_id])
      record("deleted", buyer_id)
    end

    # Told once, however long it takes.
    def hold(account, deletion, blockers)
      @db[DELETIONS].where(id: deletion[:id]).update(held_by: blockers.join(","), due_at: Sequel.lit("now() + INTERVAL '1 day'"))
      BuyerAccounts.notify(@db, account, "deletion_held", deletion[:id], blockers:)
    end

    def record(what, buyer_id)
      by = what == "deleted" ? { actor_type: "service", actor_id: "personal_data" } : { actor_type: "buyer", actor_id: buyer_id }
      Audit.record(@db, action: "personal_data.deletion_#{what}", target: "buyer:#{buyer_id}", **by)
    end

    def scheduled(buyer_id) = @db[DELETIONS].where(buyer_id:, status: "SCHEDULED")
    def due(id) = @db[DELETIONS].where(id:).get(:due_at)
  end
end
