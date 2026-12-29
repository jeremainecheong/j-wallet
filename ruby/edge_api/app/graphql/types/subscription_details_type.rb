# frozen_string_literal: true

module Types
  # A subscription with what it was charged for, backed by a
  # Jwallet::Core::V1::GetSubscriptionResponse.
  class SubscriptionDetailsType < BaseObject
    graphql_name "SubscriptionDetails"

    field :subscription, SubscriptionType, null: false
    field :payments, [SubscriptionPaymentType], null: false, method: :charges, description: "Newest first, at most 24"
    field :uses, [SubscriptionUseType], null: false, description: "Newest first, at most 30"
    field :payment_attempt, PaymentAttemptType,
          description: "The card payment that is under way; the bank may be waiting for the buyer"

    field :switches, [SubscriptionSwitchType], null: false,
                                               description: "Other plans of the shop the buyer can move to, cheapest first"

    def switches
      Subscriptions.switches(core, id: object.subscription.id, buyer_id: object.subscription.buyer_id, deadline: core_deadline)
    end

    def payment_attempt = Subscriptions.attempt(core, object, deadline: core_deadline)
  end
end
