# frozen_string_literal: true

module Mutations
  # The buyer joins a plan: the free days start, or the first period is paid.
  class StartSubscription < SubscriptionMutation
    description "Join a plan that renews by itself"

    argument :plan_id, ID, required: true
    argument :pay_with, Types::SubscriptionPayWithEnum, required: true
    argument :saved_payment_method_id, ID,
             required: false, description: "Required for CARD. For WALLET, the card that steps in when the balance is too low"
    argument :due_today_minor, GraphQL::Types::BigInt, required: true,
                                                       description: "What the buyer was shown, from subscriptionOffer"
    argument :idempotency_key, String, required: true, description: "One per attempt; reuse it when retrying"

    field :payment_attempt, Types::PaymentAttemptType, description: "Set when a card pays; poll it for the outcome"

    def resolve(plan_id:, pay_with:, due_today_minor:, idempotency_key:, saved_payment_method_id: nil)
      paying(idempotency_key) do |idempotency|
        service.start_subscription(V1::StartSubscriptionRequest.new(idempotency:, plan_id:, buyer_id: buyer_id!, pay_with:,
                                                                    card_id: saved_payment_method_id.to_s, due_today_minor:),
                                   deadline: core_deadline)
      end
    end
  end
end
