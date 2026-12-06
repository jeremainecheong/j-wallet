# frozen_string_literal: true

module Types
  # A card the buyer saved. Card numbers stay with Stripe.
  class SavedPaymentMethodType < BaseObject
    graphql_name "SavedPaymentMethod"

    field :id, ID, null: false, description: "Pass as savedPaymentMethodId to pay with this card"
    field :brand, String, null: false, description: "Lowercase card brand, e.g. visa, mastercard, amex"
    field :last4, String, null: false
    field :exp_month, Int, null: false
    field :exp_year, Int, null: false
    field :is_default, Boolean, null: false, description: "Offered first at checkout"
  end
end
