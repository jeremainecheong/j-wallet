# frozen_string_literal: true

# The merchant-facing order resource. Core's order events carry the same
# shape (Orders.event_object), so a webhook's data.object matches GET /v1/orders/:id.
module OrderPresenter
  module_function

  def call(order)
    {
      "id" => order.id,
      "object" => "order",
      "amount" => order.amount.amount_minor,
      "currency" => order.amount.currency.downcase,
      "intent" => order.intent.to_s.delete_prefix("ORDER_INTENT_").downcase,
      "status" => order.status.to_s.delete_prefix("ORDER_STATUS_").downcase,
      "merchant_reference" => order.merchant_reference,
      "created" => order.created_at&.seconds
    }
  end
end
