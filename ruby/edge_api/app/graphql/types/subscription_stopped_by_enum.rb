# frozen_string_literal: true

module Types
  class SubscriptionStoppedByEnum < BaseEnum
    graphql_name "SubscriptionStoppedBy"

    value "BUYER"
    value "SHOP"
    value "JWALLET", "It could not be charged any more"
  end
end
