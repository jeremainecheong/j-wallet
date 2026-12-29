# frozen_string_literal: true

module Types
  # Mirrors jwallet.core.v1.PaymentLinkAvailability.
  class PaymentLinkAvailabilityEnum < BaseEnum
    graphql_name "PaymentLinkAvailability"

    value "OPEN", "It can be paid", value: :PAYMENT_LINK_AVAILABILITY_OPEN
    value "SOLD_OUT", "Nothing left", value: :PAYMENT_LINK_AVAILABILITY_SOLD_OUT
    value "CLOSED", "The shop switched it off", value: :PAYMENT_LINK_AVAILABILITY_CLOSED
    value "PAUSED", "The shop cannot take payments at the moment", value: :PAYMENT_LINK_AVAILABILITY_PAUSED
  end
end
