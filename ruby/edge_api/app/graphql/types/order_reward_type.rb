# frozen_string_literal: true

module Types
  # A shop's reward at checkout, from Query.orderReward.
  class OrderRewardType < BaseObject
    graphql_name "OrderReward"

    field :shop, ShopRewardType, null: false
    field :usable, MoneyType, null: false, description: "What a payment from the balance can use; pass it as approveOrder's \
rewardMinor. A card must still be charged the least it can be, so it can use that much less"
  end
end
