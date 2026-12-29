# frozen_string_literal: true

module Types
  # Where a buyer stands at one shop. Backed by a Jwallet::Core::V1::BuyerReward message.
  class ShopRewardType < BaseObject
    graphql_name "ShopReward"

    field :merchant_id, ID, null: false
    field :merchant_name, String
    field :program, RewardProgramType, description: "Null when the shop has stopped its rewards; credit can still be spent"
    field :stamps, Int, null: false, description: "On the current card"
    field :credit, MoneyType, null: false, description: "To spend at this shop"
    field :visits, Int, null: false
    field :expires_at, GraphQL::Types::ISO8601DateTime, description: "When stamps and credit end without another visit"

    def merchant_name = object.merchant_name.presence
    def expires_at = object.expires_at && Time.at(object.expires_at.seconds).utc
  end
end
