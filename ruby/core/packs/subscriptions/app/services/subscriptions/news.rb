# frozen_string_literal: true

module Subscriptions
  # Tells the shop's systems (events) and the buyer (email) what happened, in
  # the transaction where it happened.
  module News
    module_function

    def event(db, type, record, **extra)
      row = record.row
      Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: row[:id], event_type: "subscription.#{type}",
                                         payload: { merchant_id: row[:merchant_id], **extra,
                                                    subscription: object(row, record.plan) })
    end

    # reference makes the email go out once.
    def email(db, template, record, reference, **extra)
      row = record.row
      plan = record.upcoming
      account = BuyerAccounts.find_row!(db, row[:buyer_id])
      BuyerAccounts.notify(db, account, "subscription_#{template}", reference,
                           subscription_id: row[:id], merchant: Merchants.find!(db, row[:merchant_id])[:name], plan: plan[:name],
                           amount_minor: plan[:amount], currency: plan[:currency], period_unit: plan[:period_unit],
                           period_count: plan[:period_count], **extra.transform_values { it.is_a?(Time) ? it.utc.iso8601 : it })
    end

    # The same shape as the REST API's subscription resource.
    def object(row, plan)
      {
        "id" => row[:id], "object" => "subscription", "plan" => row[:plan_id], "plan_name" => plan[:name],
        "customer" => row[:buyer_id], "status" => row[:status].downcase, "amount" => plan[:amount],
        "currency" => plan[:currency].downcase, "current_period_start" => row[:period_start].to_i,
        "current_period_end" => row[:period_end].to_i, "cancel_at_period_end" => row[:ends],
        "next_plan" => row[:next_plan_id], "pause_at_period_end" => row[:pauses], "resumes_at" => row[:resumes_at]&.to_i,
        "canceled_at" => row[:canceled_at]&.to_i, "cancel_reason" => row[:cancel_reason], "created" => row[:created_at].to_i
      }
    end
  end
end
