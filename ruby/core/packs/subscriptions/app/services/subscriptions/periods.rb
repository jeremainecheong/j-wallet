# frozen_string_literal: true

require "date"

module Subscriptions
  # The calendar of a plan. Always counted from the anchor, never from the
  # period before, so the 31st survives February.
  module Periods
    MONTHS = { "MONTH" => 1, "YEAR" => 12 }.freeze
    DAY = 24 * 60 * 60

    module_function

    # The moment n periods after a Time, in UTC.
    def after(time, plan, count)
      steps = plan[:period_count] * count
      return time.utc + (steps * 7 * DAY) if plan[:period_unit] == "WEEK"

      months(time, steps * MONTHS.fetch(plan[:period_unit]))
    end

    def months(time, count)
      time = time.getutc
      day = Date.new(time.year, time.month, time.day) >> count
      Time.utc(day.year, day.month, day.day, time.hour, time.min, time.sec + time.subsec)
    end

    # [start, end) of period `number` for a subscription anchored there.
    def bounds(plan, anchor_at:, anchor_number:, number:)
      [after(anchor_at, plan, number - anchor_number), after(anchor_at, plan, number - anchor_number + 1)]
    end

    # Days between tries of a refused renewal: done before the next period begins.
    def retry_gaps(plan) = plan[:period_unit] == "WEEK" && plan[:period_count] == 1 ? [1, 2, 2] : [1, 2, 2, 2]

    # What a plan brings in per month, for adding up plans of different periods.
    def monthly(plan)
      return plan[:amount] * 52 / 12 / plan[:period_count] if plan[:period_unit] == "WEEK"

      plan[:amount] / (MONTHS.fetch(plan[:period_unit]) * plan[:period_count])
    end
  end
end
