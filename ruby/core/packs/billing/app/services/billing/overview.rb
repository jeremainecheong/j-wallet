# frozen_string_literal: true

module Billing
  # The account as its owner sees it: plan, rates, usage this period, limits.
  class Overview
    def initialize(db)
      @db = db
    end

    # used: how many of a limit are taken, for limits other modules own.
    def call(account, merchant_id, used:)
      plan = Catalog.find!(@db, account[:plan_id])
      {
        "account_id" => account[:id], "plan" => plan,
        "pending_plan" => account[:pending_plan_id] && Catalog.find!(@db, account[:pending_plan_id]),
        "status" => account[:subscription_status]&.downcase, "has_customer" => !account[:stripe_customer_id].nil?,
        "current_period_start" => account[:current_period_start], "current_period_end" => account[:current_period_end],
        "custom_rates" => account[:custom_rates], "rates" => Rates.of(Merchants.find!(@db, merchant_id)),
        "card" => card(account), "usage" => usage(account, plan), "limits" => limits(plan, merchant_id, used)
      }
    end

    private

    # Without a subscription there is no billing period: usage is shown for
    # the calendar month.
    def usage(account, plan)
      from = account[:current_period_start] || month_start
      to = account[:current_period_end] || next_month(from)
      counted = Usage.between(@db, Accounts.billable_merchant_ids(@db, account[:id]), from, to)
      over = UsageCharges.overage(plan, counted["payments"])
      counted.merge("from" => from, "to" => to, "included" => plan["included_payments"],
                    "overage_payments" => over, "overage_amount" => over * plan["overage_price"])
    end

    # Endpoints and keys are counted per merchant, so test ones do not take
    # the places of live ones.
    def limits(plan, merchant_id, used)
      used = { "api_keys" => Merchants.api_key_count(@db, merchant_id) }.merge(used)
      LIMITS.map { |name| { "name" => name, "maximum" => plan["limits"][name], "used" => used[name] } }
    end

    def card(account)
      return unless account[:card_last4]

      { "brand" => account[:card_brand], "last4" => account[:card_last4],
        "exp_month" => account[:card_exp_month], "exp_year" => account[:card_exp_year] }
    end

    def month_start(now = Time.now.utc) = Time.utc(now.year, now.month)
    def next_month(from) = (from.to_date >> 1).then { Time.utc(it.year, it.month) }
  end
end
