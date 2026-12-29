# frozen_string_literal: true

module Types
  # What rewards did to a paid sale at the counter. Backed by its Jwallet::Core::V1::TillSale.
  class TillSaleRewardType < BaseObject
    graphql_name "TillSaleReward"

    field :used, MoneyType, null: false, description: "The part of the total a reward covered"
    field :earned, MoneyType, null: false
    field :stamps_earned, Int, null: false

    def used = object.reward_used
    def earned = object.reward_earned
  end
end
