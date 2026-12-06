# frozen_string_literal: true

module Types
  # Backed by a Jwallet::Core::V1::Order message.
  class OrderType < BaseObject
    graphql_name "Order"

    field :id, ID, null: false
    field :merchant_id, ID, null: false
    field :merchant_reference, String
    field :amount, MoneyType, null: false
    field :status, OrderStatusEnum, null: false
    field :intent, OrderIntentEnum, null: false
    field :merchant_name, String, description: "Who the buyer is paying"

    def merchant_reference = object.merchant_reference.presence
    def merchant_name = object.merchant_name.presence
  end
end
