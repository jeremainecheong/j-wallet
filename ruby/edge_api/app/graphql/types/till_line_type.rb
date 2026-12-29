# frozen_string_literal: true

module Types
  # One line of a sale at the counter.
  class TillLineType < BaseObject
    graphql_name "TillLine"

    field :name, String, null: false
    field :price, MoneyType, null: false, description: "For one"
    field :quantity, Integer, null: false
  end
end
