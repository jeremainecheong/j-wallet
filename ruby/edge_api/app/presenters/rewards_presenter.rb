# frozen_string_literal: true

# A shop's rewards as the dashboard sees them: its terms and how they are doing.
module RewardsPresenter
  module_function

  def call(found)
    { "program" => found.program && program(found.program), "members" => found.members,
      "returning_members" => found.returning_members, "unclaimed" => found.unclaimed,
      "outstanding" => BillingPresenter.money(found.outstanding),
      "last_30_days" => { "visits" => found.visits, "sales" => BillingPresenter.money(found.sales),
                          "repeat_sales" => BillingPresenter.money(found.repeat_sales),
                          "cost" => BillingPresenter.money(found.cost),
                          "fees_saved" => BillingPresenter.money(found.fees_saved) },
      "weeks" => found.weeks.map do |week|
        { "starts_on" => week.starts_on, "repeat_sales_minor" => week.repeat_sales_minor, "cost_minor" => week.cost_minor }
      end }
  end

  def program(program)
    { "id" => program.id, "kind" => program.kind.downcase, "currency" => program.currency, "every" => program.every.nonzero?,
      "reward_amount" => program.reward_amount_minor.nonzero?, "percent_bps" => program.percent_bps.nonzero?,
      "min_purchase" => program.min_purchase_minor, "expiry_months" => program.expiry_months,
      "started_at" => BillingPresenter.time(program.created_at) }
  end
end
