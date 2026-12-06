# frozen_string_literal: true

module Types
  # Mirrors jwallet.core.v1.OrderIntent.
  class OrderIntentEnum < BaseEnum
    graphql_name "OrderIntent"

    value "CAPTURE", "Take the money when the buyer approves", value: :ORDER_INTENT_CAPTURE
    value "AUTHORIZE", "Hold the money for the merchant to capture later", value: :ORDER_INTENT_AUTHORIZE
  end
end
