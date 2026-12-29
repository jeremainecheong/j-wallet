# frozen_string_literal: true

module Types
  class RewardKindEnum < BaseEnum
    graphql_name "RewardKind"

    value "STAMPS", "Every so many visits, one is on the shop"
    value "CASHBACK", "A share of what was paid, to spend at the same shop"
  end
end
