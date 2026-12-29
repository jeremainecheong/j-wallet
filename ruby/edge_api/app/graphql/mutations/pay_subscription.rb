# frozen_string_literal: true

module Mutations
  # The buyer pays what is overdue, or starts a paused subscription again.
  class PaySubscription < SubscriptionMutation
    description "Pay an overdue subscription, or start a paused one again"

    argument :id, ID, required: true
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "What the buyer was shown: the plan's price"
    argument :idempotency_key, String, required: true, description: "One per attempt; reuse it when retrying"

    field :payment_attempt, Types::PaymentAttemptType, description: "Set when a card pays; poll it for the outcome"

    def resolve(id:, amount_minor:, idempotency_key:)
      paying(idempotency_key) do |idempotency|
        service.pay_subscription(V1::PaySubscriptionRequest.new(idempotency:, id:, buyer_id: buyer_id!, amount_minor:),
                                 deadline: core_deadline)
      end
    end
  end
end
