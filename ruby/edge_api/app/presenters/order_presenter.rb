# frozen_string_literal: true

# The merchant-facing order resource. Core's order events carry the same
# core fields (Orders.event_object); checkout_url, return_url and payment are REST only.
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
      "created" => order.created_at&.seconds,
      # The captured payment, once completed; refunds are made against it.
      "payment" => order.payment_id.presence,
      # Send the buyer here to pay; they come back to return_url, if one was given.
      "checkout_url" => "#{ENV.fetch('CHECKOUT_BASE_URL', 'http://localhost:3000/checkout').chomp('/')}/#{order.id}",
      "return_url" => order.return_url.presence,
      "payment_link" => order.payment_link_id.presence,
      # Only on a paid order that a shop reward covered part of.
      **(order.reward ? { "reward" => order.reward.amount_minor } : {})
    }
  end
end
