# frozen_string_literal: true

module Types
  # The rows of an invoice. Each is backed by core's message and the invoice's currency.
  module InvoiceParts
    # Row: a line, tax or payment. currency: the invoice's.
    Row = Data.define(:row, :currency) do
      def money(name) = Jwallet::Core::V1::Money.new(amount_minor: row[name], currency:)
    end

    # What was sold.
    class Line < BaseObject
      graphql_name "InvoiceLine"

      field :name, String, null: false
      field :quantity, String, null: false, description: "\"3\" or \"1.5\""
      field :price, MoneyType, null: false, description: "For one, with or without tax as taxInclusive says"
      field :amount, MoneyType, null: false, description: "Price times quantity, with or without tax as taxInclusive says"

      def name = object.row.name
      def quantity = object.row.quantity
      def price = object.money("price_minor")
      def amount = object.money("listed_minor")
    end

    # Money that came in.
    class Payment < BaseObject
      graphql_name "InvoicePayment"

      field :amount, MoneyType, null: false
      field :refunded, MoneyType, null: false
      field :method, String, null: false, resolver_method: :paid_with,
                             description: "BALANCE, CARD or SPLIT; CASH, BANK_TRANSFER, CHEQUE or OTHER when paid directly"
      field :paid_on, String, null: false, description: "The day, such as 2027-01-31"

      def amount = object.money("amount_minor")
      def refunded = object.money("refunded_minor")
      def paid_with = object.row["method"]
      def paid_on = object.row.paid_at[0, 10]
    end
  end
end
