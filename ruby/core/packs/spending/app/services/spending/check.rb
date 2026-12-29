# frozen_string_literal: true

module Spending
  # Tells the owner of a budget when most of it is used, and when all of it
  # is: once each in a month, and never again if a refund and another purchase
  # cross the same line twice.
  class Check
    LEVELS = [100, 80].freeze

    # How much of a budget is used now, as the columns that remember what its owner knows.
    def self.standing(db, wallet, budget)
      month = Spending.this_month(db, budget[:time_zone])
      rows = Totals.new(db, wallet).since(month, budget[:time_zone])
      rows = rows.select { it[:merchant_id] == budget[:merchant_id] } if budget[:merchant_id]
      spent = rows.sum { it[:amount] }
      { told_month: month.strftime("%Y-%m"), told_level: LEVELS.find { spent * 100 >= budget[:amount] * it } || 0, spent: }
    end

    def initialize(db)
      @db = db
    end

    # True when the owner is told something new.
    def call(id)
      Jwallet::Shared::Db.transaction(@db) do
        budget = @db[BUDGETS].where(id:).for_update.first or next false
        now = self.class.standing(@db, Wallet.find!(@db, budget[:wallet_id]), budget)
        known = budget[:told_month] == now[:told_month] ? budget[:told_level] : 0
        @db[BUDGETS].where(id:).update(checked_at: Sequel::CURRENT_TIMESTAMP, told_month: now[:told_month],
                                       told_level: [known, now[:told_level]].max)
        next false if now[:told_level] <= known

        tell(budget, now)
        true
      end
    end

    private

    def tell(budget, now)
      Jwallet::Shared::Outbox.append(@db, topic: Wallet::EVENTS_TOPIC, partition_key: budget[:wallet_id],
                                          event_type: "wallet.budget.reached",
                                          payload: { budget_id: budget[:id], wallet_id: budget[:wallet_id],
                                                     month: now[:told_month], level: now[:told_level],
                                                     budget_minor: budget[:amount], spent_minor: now[:spent],
                                                     currency: "USD" })
    end
  end
end
