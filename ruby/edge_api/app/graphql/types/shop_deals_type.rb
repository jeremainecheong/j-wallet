# frozen_string_literal: true

module Types
  # The prepaid deals a shop sells now, cheapest first. Backed by a Jwallet::Core::V1::ListShopDealsResponse message.
  class ShopDealsType < BaseObject
    graphql_name "ShopDeals"

    field :merchant_id, ID, null: false
    field :merchant_name, String
    field :deals, [DealType], null: false

    def merchant_name = object.merchant_name.presence
  end
end
