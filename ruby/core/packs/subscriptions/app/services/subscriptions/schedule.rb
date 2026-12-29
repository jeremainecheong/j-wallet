# frozen_string_literal: true

module Subscriptions
  # When a subscription next needs something done: a word to the buyer ahead
  # of time, or what happens at the end of the period or pause itself.
  module Schedule
    DAY = Periods::DAY

    module_function

    # Time, or nil for never.
    def due_at(row, plan)
      at = turning_point(row) or return
      lead = notice(row, plan)
      lead && row[:reminded_for] != at ? at - (lead * DAY) : at
    end

    # The end of what is paid for, free or paused. nil when paused for good.
    def turning_point(row) = row[:status] == "PAUSED" ? row[:resumes_at] : row[:period_end]

    # How many days ahead the buyer hears of the next payment, or nil. Those
    # on a short paid period get a receipt often enough; from a balance with
    # no card behind it, core still looks ahead, to say when it is too low.
    def notice(row, plan)
      return if row[:ends] || row[:pauses]
      return 3 if row[:status] == "PAUSED"
      return (3 if plan[:trial_days] >= 7) if row[:status] == "TRIALING"
      return 7 if long?(plan)

      return unless row[:method] == "WALLET" && row[:card_id].nil?

      plan[:period_unit] == "WEEK" ? 1 : 2
    end

    # Told only if the balance would not cover it.
    def quiet?(row, plan) = row[:status] == "ACTIVE" && !long?(plan)

    def long?(plan) = plan[:period_unit] == "YEAR" || (plan[:period_unit] == "MONTH" && plan[:period_count] >= 6)
    private_class_method :long?
  end
end
