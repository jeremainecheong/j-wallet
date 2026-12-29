# frozen_string_literal: true

module Types
  # One choice of an option.
  class StoreChoiceType < BaseObject
    graphql_name "StoreChoice"

    field :id, ID, null: false
    field :name, String, null: false
    field :price_minor, GraphQL::Types::BigInt, null: false, description: "Added to the item's price"
    field :sold_out, Boolean, null: false
  end
end
