# frozen_string_literal: true

module Types
  # Money to spend at one shop, sold for less than it is worth there. Backed by a Jwallet::Core::V1::Deal message.
  class DealType < BaseObject
    graphql_name "Deal"

    field :id, ID, null: false
    field :item, DealItemType, description: "Null for a deal that is only about money"
    field :price, MoneyType, null: false, description: "What the buyer pays"
    field :value, MoneyType, null: false, description: "What they can then spend at the shop"
  end
end
