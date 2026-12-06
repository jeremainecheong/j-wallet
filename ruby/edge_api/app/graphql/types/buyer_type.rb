# frozen_string_literal: true

module Types
  # The signed-in buyer.
  class BuyerType < BaseObject
    graphql_name "Buyer"

    field :id, ID, null: false
  end
end
