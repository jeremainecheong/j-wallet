# frozen_string_literal: true

# The merchant-facing card payment (one Stripe PaymentIntent attempt for an
# order). "unknown" means a Stripe call was lost and the outcome is being
# resolved; it is never a failure.
module CardPaymentPresenter
  module_function

  def call(attempt)
    status = attempt.status.to_s.delete_prefix("CARD_PAYMENT_STATUS_").downcase
    {
      "id" => attempt.attempt_id,
      "object" => "card_payment",
      "order" => attempt.order_id,
      "amount" => attempt.amount&.amount_minor,
      "currency" => attempt.amount&.currency&.downcase,
      "status" => status,
      "capture_method" => attempt.capture_method,
      "payment_intent" => attempt.payment_intent_id.presence,
      # For finishing 3-D Secure in the buyer's browser.
      "client_secret" => (attempt.client_secret.presence if status == "requires_action"),
      "failure_code" => attempt.failure_code.presence,
      "failure_message" => attempt.failure_message.presence
    }
  end
end
