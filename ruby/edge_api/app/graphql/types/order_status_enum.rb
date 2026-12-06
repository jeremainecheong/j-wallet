# frozen_string_literal: true

module Types
  # Mirrors jwallet.core.v1.OrderStatus.
  class OrderStatusEnum < BaseEnum
    graphql_name "OrderStatus"

    value "CREATED", "Waiting for the buyer to pay", value: :ORDER_STATUS_CREATED
    value "APPROVED", "Approved by the buyer, not yet captured", value: :ORDER_STATUS_APPROVED
    value "COMPLETED", "Paid", value: :ORDER_STATUS_COMPLETED
    value "VOIDED", "Cancelled; cannot be paid", value: :ORDER_STATUS_VOIDED
  end
end
