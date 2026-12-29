# frozen_string_literal: true

module Types
  # Mirrors jwallet.core.v1.PaymentLinkPricing.
  class PaymentLinkPricingEnum < BaseEnum
    graphql_name "PaymentLinkPricing"

    value "FIXED", "Everyone pays the same", value: :PAYMENT_LINK_PRICING_FIXED
    value "OPEN", "The buyer chooses the amount", value: :PAYMENT_LINK_PRICING_OPEN
  end
end
