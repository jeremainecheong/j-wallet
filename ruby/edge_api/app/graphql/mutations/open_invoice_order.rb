# frozen_string_literal: true

module Mutations
  # The customer decided how much of an invoice to pay now: the order for it,
  # to be paid like any other.
  class OpenInvoiceOrder < BaseMutation
    include InvoiceAnswers

    description "Create the order that pays an invoice, or a part of it. Asking again for the same amount returns the same order."

    argument :code, String, required: true
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "remaining, dueNow, or a part when partPayments"

    field :order, Types::OrderType
    field :errors, [Types::UserErrorType], null: false

    WRONG = "That amount cannot be paid here. Reload the page to see what is left."

    def resolve(code:, amount_minor:)
      return failure(:INVALID, WRONG) unless amount_minor.between?(1, (2**63) - 1)

      on_invoice(code, invalid: WRONG) do
        { order: core.invoices.open_invoice_order(V1::OpenInvoiceOrderRequest.new(code:, amount_minor:), deadline: core_deadline).order }
      end
    end
  end
end
