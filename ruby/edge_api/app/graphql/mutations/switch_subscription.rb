# frozen_string_literal: true

module Mutations
  # The buyer moves to another plan of the same shop.
  class SwitchSubscription < SubscriptionMutation
    description "Move a subscription to another plan of the shop. KEEP in changeSubscription takes back a PERIOD_END move"

    argument :id, ID, required: true
    argument :plan_id, ID, required: true
    argument :when, Types::SubscriptionSwitchWhenEnum, required: true, as: :at
    argument :due_today_minor, GraphQL::Types::BigInt, required: false, default_value: 0,
                                                       description: "What the buyer was shown; 0 for PERIOD_END"
    argument :idempotency_key, String, required: true, description: "One per attempt; reuse it when retrying"

    field :payment_attempt, Types::PaymentAttemptType, description: "Set when a card pays; the plan changes once it has"

    def resolve(id:, plan_id:, at:, due_today_minor:, idempotency_key:)
      paying(idempotency_key) do |idempotency|
        service.switch_subscription(V1::SwitchSubscriptionRequest.new(idempotency:, id:, plan_id:, buyer_id: buyer_id!,
                                                                      when: at, due_today_minor:), deadline: core_deadline)
      end
    end
  end
end
