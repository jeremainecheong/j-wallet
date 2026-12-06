# frozen_string_literal: true

module Types
  # An order with the ways the signed-in buyer can pay it.
  class CheckoutType < BaseObject
    graphql_name "Checkout"

    field :order, OrderType, null: false
    field :funding_options, [FundingOptionType], null: false
  end
end
