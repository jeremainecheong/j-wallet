# frozen_string_literal: true

module SharedDemo
  # A visitor may write, change, send, pay and cancel an invoice of their own, in our
  # words and without an email. The ones the demo shops sent stay as they are,
  # because an invoice is paid only once.
  module Invoices
    CUSTOMER = "A visitor's customer"
    ITEM = "A visitor's item"
    MAX_LINES = 5

    module_function

    def own?(invoice) = invoice.customer_name == CUSTOMER

    def anonymous!(draft)
      draft.customer_name = CUSTOMER
      %w[customer_email customer_address note].each { draft[it] = "" }
      lines = draft.lines.first(MAX_LINES).map do |line|
        Jwallet::Core::V1::InvoiceLine.new(name: ITEM, quantity: "1", price_minor: [line.price_minor, MAX_AMOUNT / MAX_LINES].min)
      end
      draft.lines.replace(lines)
    end
  end
end
