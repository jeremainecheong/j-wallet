# frozen_string_literal: true

module Mutations
  # The customer said yes to a quote, under their name.
  class AcceptQuote < BaseMutation
    include InvoiceAnswers

    description "Accept a quote, which turns it into an invoice. Accepting twice returns the same invoice."

    argument :code, String, required: true
    argument :name, String, required: true, description: "Who accepts it"

    field :invoice, Types::InvoiceType, description: "The invoice to pay"
    field :errors, [Types::UserErrorType], null: false

    def resolve(code:, name:)
      name = SharedDemo::Invoices::CUSTOMER if SharedDemo.on?
      on_invoice(code, invalid: "Type your name to accept the quote.") do
        { invoice: core.invoices.accept_quote(V1::AcceptQuoteRequest.new(code:, name:), deadline: core_deadline).invoice }
      end
    end
  end
end
