# frozen_string_literal: true

# What a shop may pay itself now, for the dashboard. blocked and
# instant_blocked are codes the dashboard puts into words, or null.
module PayoutOptionsPresenter
  module_function

  def call(options)
    {
      "currency" => options.currency.downcase, "available" => options.available_minor, "payable" => options.payable_minor,
      "owed" => options.owed_minor, "minimum" => options.minimum_minor,
      "blocked" => options.blocked.presence, "blocked_until" => options.blocked_until.presence,
      "instant" => {
        "blocked" => options.instant_blocked.presence, "maximum" => options.instant_maximum_minor,
        "left_today" => options.instant_left_today, "fee_bps" => options.fee_bps, "fee_minimum" => options.fee_minimum_minor
      },
      "bank" => options.bank&.to_h&.slice(:name, :last4, :kind, :instant),
      "schedule" => schedule(options.schedule)
    }
  end

  def schedule(schedule)
    {
      "frequency" => schedule.frequency, "weekday" => schedule.weekday.nonzero?,
      "day_of_month" => schedule.day_of_month.nonzero?, "next_run" => schedule.next_run.presence
    }
  end
end
