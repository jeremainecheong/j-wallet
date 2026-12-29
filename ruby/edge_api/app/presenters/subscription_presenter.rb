# frozen_string_literal: true

# What a shop sells that renews by itself: the merchant-facing plan,
# subscription and payment resources, and the figures on the dashboard.
module SubscriptionPresenter
  PAY_WITH = { "WALLET" => "balance", "CARD" => "card" }.freeze

  PEOPLE = { "BUYER" => "customer", "SHOP" => "shop", "JWALLET" => "jwallet" }.freeze

  module_function

  def plan(plan)
    {
      "id" => plan.id,
      "object" => "subscription_plan",
      "url" => URI.join(ENV.fetch("PAYMENT_LINK_BASE_URL", "http://localhost:3000/pay"), "/join/#{plan.code}").to_s,
      "status" => plan.status.downcase,
      "name" => plan.name,
      "description" => plan.description,
      **terms(plan),
      "trial_days" => plan.trial_days,
      "includes" => includes(plan),
      "switchable" => plan.switchable,
      "subscribers" => { "active" => plan.active, "trialing" => plan.trialing, "past_due" => plan.past_due,
                         "paused" => plan.paused },
      "created" => plan.created_at&.seconds
    }
  end

  def terms(plan)
    { "amount" => plan.price.amount_minor, "currency" => plan.price.currency.downcase,
      "period_unit" => plan.period_unit.downcase, "period_count" => plan.period_count }
  end

  # What people get to use, such as one coffee a day; nil for nothing.
  def includes(plan)
    return if plan.includes.empty?

    { "name" => plan.includes, "count" => plan.includes_count, "every" => plan.includes_every.downcase }
  end

  # contacts: whether whoever asks may see who the customer is.
  def subscription(sub, contacts: true)
    {
      "id" => sub.id,
      "object" => "subscription",
      "plan" => sub.plan.id,
      "plan_name" => sub.plan.name,
      "next_plan" => sub.next_plan&.id,
      "next_plan_name" => sub.next_plan&.name,
      "customer" => sub.buyer_id,
      "customer_email" => (sub.buyer_email.presence if contacts),
      "status" => sub.status.downcase,
      **terms(sub.plan),
      "pay_with" => PAY_WITH[sub.pay_with],
      "includes" => includes(sub.plan)&.merge("left" => sub.uses_left, "more_at" => sub.more_at&.seconds),
      **dates(sub),
      "created" => sub.created_at&.seconds
    }
  end

  def dates(sub)
    {
      "current_period_start" => sub.period_start&.seconds,
      "current_period_end" => sub.period_end&.seconds,
      "cancel_at_period_end" => sub.ends,
      "pause_at_period_end" => sub.pauses,
      "resumes_at" => sub.resumes_at&.seconds,
      "stopped_by" => PEOPLE[sub.stopped_by],
      "canceled_at" => sub.canceled_at&.seconds,
      "cancel_reason" => sub.cancel_reason.presence,
      "failure_code" => sub.failure_code.presence,
      "next_try_at" => sub.next_try_at&.seconds
    }
  end

  def payment(charge)
    {
      "id" => charge.id,
      "object" => "subscription_payment",
      "order" => charge.order_id,
      "plan_name" => charge.plan_name.presence,
      "amount" => charge.amount.amount_minor,
      "credit" => charge.credit&.amount_minor.to_i,
      "currency" => charge.amount.currency.downcase,
      "status" => charge.status.downcase,
      "period_start" => charge.period_start&.seconds,
      "period_end" => charge.period_end&.seconds,
      "tries" => charge.tries,
      "failure_code" => charge.failure_code.presence,
      "paid_at" => charge.paid_at&.seconds
    }
  end

  def use(use, contacts: true)
    {
      "id" => use.id,
      "object" => "subscription_use",
      "subscription" => use.subscription_id,
      "plan_name" => use.plan_name,
      "name" => use.includes,
      "number" => use.number,
      "customer_email" => (use.buyer_email.presence if contacts),
      "used_by" => PEOPLE[use.used_by],
      "used_at" => use.used_at&.seconds,
      "undone_at" => use.undone_at&.seconds
    }
  end

  def results(found)
    {
      "monthly" => money(found.monthly),
      "people" => { "active" => found.active, "trialing" => found.trialing, "past_due" => found.past_due,
                    "paused" => found.paused },
      "last_30_days" => { "joined" => found.joined, "left" => found.left, "taken" => money(found.taken),
                          "recovered" => money(found.recovered), "used" => found.used },
      "weeks" => found.weeks.map do |week|
        { "starts_on" => week.starts_on, "taken_minor" => week.taken_minor, "payments" => week.payments }
      end
    }
  end

  def money(amount) = { "amount_minor" => amount.amount_minor, "currency" => amount.currency }
end
