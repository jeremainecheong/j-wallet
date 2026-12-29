# frozen_string_literal: true

module Mutations
  # The customer said no to a quote.
  class DeclineQuote < BaseMutation
    include InvoiceAnswers

    description "Decline a quote. The shop is told."

    argument :code, String, required: true

    field :invoice, Types::InvoiceType, description: "The quote, declined"
    field :errors, [Types::UserErrorType], null: false

    def resolve(code:)
      on_invoice(code, invalid: "This quote cannot be declined.") do
        { invoice: core.invoices.decline_quote(V1::DeclineQuoteRequest.new(code:), deadline: core_deadline).invoice }
      end
    end
  end
end
