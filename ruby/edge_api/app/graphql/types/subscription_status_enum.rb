# frozen_string_literal: true

module Types
  class SubscriptionStatusEnum < BaseEnum
    graphql_name "SubscriptionStatus"

    value "JOINING", "The first payment is under way"
    value "TRIALING", "Free for now"
    value "ACTIVE", "Paid up"
    value "PAST_DUE", "A payment did not go through and is being tried again"
    value "PAUSED", "Not charged for now"
    value "CANCELED", "Over"
  end
end
