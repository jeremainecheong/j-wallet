# frozen_string_literal: true

module Types
  # One line of a basket. Prices are the shop's, never the page's.
  class StoreOrderLineInput < BaseInputObject
    graphql_name "StoreOrderLineInput"

    argument :item_id, ID, required: true
    argument :choices, [ID], required: true, description: "The ids of what was chosen"
    argument :quantity, Integer, required: true
  end
end
