# frozen_string_literal: true

# The merchant-facing order resource. Core's order events carry the same
# core fields (Orders.event_object); the rest is REST only. A refund never
# changes status, so integrations that wait for "completed" keep working.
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
      # Card refunds count from the moment they are asked for, until they fail.
      "amount_refunded" => order.refunded_minor,
      "refunded" => refunded?(order),
      # Send the buyer here to pay; they come back to return_url, if one was given.
      "checkout_url" => "#{ENV.fetch('CHECKOUT_BASE_URL', 'http://localhost:3000/checkout').chomp('/')}/#{order.id}",
      "return_url" => order.return_url.presence,
      # The code the buyer used. amount is what is left to pay.
      "discount" => discount(order),
      **made_from(order),
      # Only on a paid order that a shop reward covered part of.
      **(order.reward ? { "reward" => order.reward.amount_minor } : {}),
      **made_of(order)
    }
  end

  # The payment link or the invoice it pays, if any.
  def made_from(order) = { "payment_link" => order.payment_link_id.presence, "invoice" => order.invoice_id.presence }

  def discount(order)
    order.discount_minor.zero? ? nil : { "code" => order.discount_code, "amount" => order.discount_minor }
  end

  # Only on one order read by itself, and only when there is something to say.
  def made_of(order)
    return {} if order.lines.empty?

    lines = order.lines.map do |line|
      { "kind" => line.kind.downcase, "name" => line.name, "detail" => line.detail.presence, "quantity" => line.quantity,
        "amount" => line.amount_minor, "tax" => line.tax_minor }
    end
    { "lines" => lines, "amount_tax" => order.taxes.sum(&:amount_minor), "taxes" => TaxPresenter.amounts(order.taxes) }
  end

  def refunded?(order) = order.refunded_minor.positive? && order.refunded_minor >= order.amount.amount_minor
end
