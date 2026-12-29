# frozen_string_literal: true

module Types
  # How far an order placed ahead is.
  class StoreOrderStateEnum < BaseEnum
    graphql_name "StoreOrderState"

    value "UNPAID", "Waiting for the customer to pay", value: :STORE_ORDER_STATE_UNPAID
    value "PAYING", "A card payment is under way; it may still be declined", value: :STORE_ORDER_STATE_PAYING
    value "EXPIRED", "Nobody paid in time", value: :STORE_ORDER_STATE_EXPIRED
    value "NEW", "Paid; the shop has not started", value: :STORE_ORDER_STATE_NEW
    value "PREPARING", "The shop is making it", value: :STORE_ORDER_STATE_PREPARING
    value "READY", "Waiting to be picked up", value: :STORE_ORDER_STATE_READY
    value "COLLECTED", "Picked up", value: :STORE_ORDER_STATE_COLLECTED
    value "CANCELLED", "Cancelled and refunded", value: :STORE_ORDER_STATE_CANCELLED
  end
end
