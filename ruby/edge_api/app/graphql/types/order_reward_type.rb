# frozen_string_literal: true

module Types
  # A shop's reward at checkout, from Query.orderReward.
  class OrderRewardType < BaseObject
    graphql_name "OrderReward"

    field :shop, ShopRewardType, null: false
    field :usable, MoneyType, null: false, description: "What this order can use; pass it as approveOrder's rewardMinor"
  end
end
