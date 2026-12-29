# frozen_string_literal: true

module Types
  # A discount code on an order or a sale, backed by a hash {code:, amount:}.
  class OrderDiscountType < BaseObject
    graphql_name "OrderDiscount"

    field :code, String, null: false
    field :amount, MoneyType, null: false, description: "What it takes off the price"
  end
end
