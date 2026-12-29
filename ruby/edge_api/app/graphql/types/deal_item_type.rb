# frozen_string_literal: true

module Types
  # What a deal comes to in things: 10 flat whites for the price of 9. Backed by a Jwallet::Core::V1::DealItem message.
  class DealItemType < BaseObject
    graphql_name "DealItem"

    field :name, String, null: false
    field :pieces, Int, null: false, description: "How many the value buys, at the price of one when the deal was made"
    field :paid_pieces, Int, null: false, description: "How many of them the buyer pays for"
  end
end
