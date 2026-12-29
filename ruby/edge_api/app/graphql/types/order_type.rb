# frozen_string_literal: true

module Types
  # Backed by a Jwallet::Core::V1::Order message.
  class OrderType < BaseObject
    graphql_name "Order"

    field :id, ID, null: false
    field :merchant_id, ID, null: false
    field :merchant_reference, String
    field :amount, MoneyType, null: false
    field :status, OrderStatusEnum, null: false
    field :intent, OrderIntentEnum, null: false
    field :merchant_name, String, description: "Who the buyer is paying"
    field :reward, MoneyType, description: "Once paid: how much a shop reward covered"
    field :discount, OrderDiscountType, description: "The code on it, already taken off amount; null without one"
    field :return_url, String, description: "The merchant's page to go back to after paying"

    field :payment_link_id, ID, description: "The payment link it was made from; its merchantReference is then the link's title"

    field :taxes, [TaxAmountType], null: false, description: "The tax inside the amount, by rate"
    field :tax_number, String, description: "The shop's tax registration number"

    def taxes = TaxAmountType.of(object.taxes, object.amount.currency)
    def tax_number = object.tax_number.presence
    field :invoice_id, ID, description: "The invoice it pays, or a part of it"

    def invoice_id = object.invoice_id.presence
    def merchant_reference = object.merchant_reference.presence
    def merchant_name = object.merchant_name.presence
    def payment_link_id = object.payment_link_id.presence

    def discount
      return if object.discount_minor.zero?

      { code: object.discount_code,
        amount: Jwallet::Core::V1::Money.new(amount_minor: object.discount_minor, currency: object.amount.currency) }
    end

    def return_url = object.return_url.presence
  end
end
