# frozen_string_literal: true

module Types
  # What a buyer sees of a payment link, backed by a
  # Jwallet::Core::V1::PaymentLink from ResolvePaymentLink.
  class PaymentLinkType < BaseObject
    graphql_name "PaymentLink"

    field :code, String, null: false
    field :title, String, null: false
    field :description, String
    field :merchant_name, String, null: false
    field :pricing, PaymentLinkPricingEnum, null: false
    field :amount, MoneyType, description: "The price, when it is fixed"
    field :minimum, MoneyType, description: "The least a buyer may choose, when the price is open"
    field :maximum, MoneyType, description: "The most a buyer may choose, when the price is open"
    field :suggested, MoneyType, description: "What to start the amount with, when the price is open"
    field :remaining, Integer, description: "How many are left; null when there is no limit"
    field :availability, PaymentLinkAvailabilityEnum, null: false

    def description = object.description.presence
    def remaining = object.has_remaining? ? object.remaining : nil
  end
end
