# frozen_string_literal: true

# The merchant-facing refund. Card refunds stay "pending" until Stripe
# confirms them; a "failed" refund returned nothing and the amount can be
# refunded again.
module RefundPresenter
  module_function

  def call(refund)
    {
      "id" => refund.id,
      "object" => "refund",
      "order" => refund.order_id,
      "payment" => refund.payment_id,
      "amount" => refund.amount.amount_minor,
      "currency" => refund.amount.currency.downcase,
      "status" => refund.status.to_s.delete_prefix("REFUND_STATUS_").downcase,
      "reason" => refund.reason.presence,
      "failure_reason" => refund.failure_reason.presence
    }
  end
end
