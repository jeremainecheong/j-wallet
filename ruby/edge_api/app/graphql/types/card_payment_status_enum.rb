# frozen_string_literal: true

module Types
  # Mirrors jwallet.core.v1.CardPaymentStatus. UNKNOWN means a Stripe call got
  # no answer yet; it is never a failure.
  class CardPaymentStatusEnum < BaseEnum
    graphql_name "CardPaymentStatus"

    value "PENDING", "Sent to Stripe, waiting for the result", value: :CARD_PAYMENT_STATUS_PENDING
    value "REQUIRES_ACTION", "The buyer must finish 3-D Secure", value: :CARD_PAYMENT_STATUS_REQUIRES_ACTION
    value "PROCESSING", "A bank payment is on its way; this takes days", value: :CARD_PAYMENT_STATUS_PROCESSING
    value "AUTHORIZED", "The card is authorized; the merchant captures later", value: :CARD_PAYMENT_STATUS_AUTHORIZED
    value "CAPTURE_REQUESTED", "Capture is in progress", value: :CARD_PAYMENT_STATUS_CAPTURE_REQUESTED
    value "CANCEL_REQUESTED", "Cancel is in progress", value: :CARD_PAYMENT_STATUS_CANCEL_REQUESTED
    value "CAPTURED", "Paid", value: :CARD_PAYMENT_STATUS_CAPTURED
    value "DECLINED", "The card was declined", value: :CARD_PAYMENT_STATUS_DECLINED
    value "CANCELED", "Canceled before it was paid", value: :CARD_PAYMENT_STATUS_CANCELED
    value "UNKNOWN", "Still being confirmed with Stripe", value: :CARD_PAYMENT_STATUS_UNKNOWN
    value "FAILED", "Stripe rejected the request; nothing was charged", value: :CARD_PAYMENT_STATUS_FAILED
  end
end
