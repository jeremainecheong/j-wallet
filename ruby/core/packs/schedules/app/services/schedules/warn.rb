# frozen_string_literal: true

module Schedules
  # Says a day ahead that a wallet is short of what is about to leave it.
  class Warn
    def initialize(db)
      @db = db
    end

    # True when the owner is told.
    def call(id)
      Jwallet::Shared::Db.transaction(@db) do
        schedule = @db[TABLE].where(id:, status: "ACTIVE").for_update.first
        next false if schedule.nil? || schedule[:warned_for] == schedule[:next_on]

        Schedules.save(@db, schedule, warned_for: schedule[:next_on])
        free = Wallet::Limits.free(@db, Wallet.find!(@db, schedule[:wallet_id]))
        next false if free >= schedule[:amount]

        tell(schedule, free)
        true
      end
    end

    private

    def tell(schedule, free)
      Jwallet::Shared::Outbox.append(@db, topic: Wallet::EVENTS_TOPIC, partition_key: schedule[:wallet_id],
                                          event_type: "wallet.schedule.short",
                                          payload: { schedule_id: schedule[:id], wallet_id: schedule[:wallet_id],
                                                     due_on: schedule[:next_on].iso8601, amount_minor: schedule[:amount],
                                                     free_minor: free, currency: schedule[:currency] })
    end
  end
end
