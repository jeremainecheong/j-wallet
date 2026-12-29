# frozen_string_literal: true

module Types
  # The sales tax an item is sold under.
  class StoreTaxRateType < BaseObject
    graphql_name "StoreTaxRate"

    field :id, ID, null: false
    field :name, String, null: false
    field :percent_ppm, Integer, null: false, description: "In parts per million: 88750 is 8.875%"
  end
end
