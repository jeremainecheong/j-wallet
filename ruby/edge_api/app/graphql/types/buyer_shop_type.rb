# frozen_string_literal: true

module Types
  # What a buyer has paid for ahead at one shop, and what more it sells. Backed by a Jwallet::Core::V1::BuyerShop message.
  class BuyerShopType < BaseObject
    graphql_name "BuyerShop"

    field :merchant_id, ID, null: false
    field :merchant_name, String
    field :held, MoneyType, null: false, description: "Paid for and not spent yet: only this shop takes it"
    field :frozen, MoneyType, null: false, description: "The part of held that waits while the payment for it is checked"
    field :deals, [DealType], null: false, description: "On offer now, cheapest first"

    def merchant_name = object.merchant_name.presence
  end
end
