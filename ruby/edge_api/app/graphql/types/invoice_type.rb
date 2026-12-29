# frozen_string_literal: true

module Types
  # What the customer sees of an invoice or a quote. Backed by a
  # Jwallet::Core::V1::Invoice from ResolveInvoice.
  class InvoiceType < BaseObject
    graphql_name "Invoice"

    field :code, String, null: false
    field :quote, Boolean, null: false, description: "Whether it is a quote, to accept or decline, and not yet an invoice"
    field :status, InvoiceStatusEnum, null: false
    field :number, String, null: false
    field :merchant_name, String, null: false
    field :merchant_address, String
    field :merchant_tax_number, String
    field :customer_name, String, null: false
    field :customer_email, String, description: "Where it was sent, and where receipts go unless another address is given"
    field :customer_address, String
    field :lines, [InvoiceParts::Line], null: false
    field :taxes, [TaxAmountType], null: false
    field :tax_inclusive, Boolean, null: false, description: "Whether the prices on the lines include tax"
    field :subtotal, MoneyType, null: false, description: "Without tax"
    field :total, MoneyType, null: false
    field :deposit, MoneyType, description: "Asked for first; null for none"
    field :part_payments, Boolean, null: false, description: "Whether any part of it may be paid"
    field :minimum, MoneyType, null: false, description: "The least a part may be, and the least a part may leave"
    field :paid, MoneyType, null: false
    field :remaining, MoneyType, null: false
    field :due_now, MoneyType, null: false, description: "The rest of the deposit, else all that remains"
    field :refunded, MoneyType, null: false
    field :payments, [InvoiceParts::Payment], null: false
    field :note, String
    field :issued_on, String, null: false
    field :due_on, String, null: false, description: "For a quote, the last day to accept it"
    field :payable, Boolean, null: false, description: "False while the shop cannot take payments"
    field :paying_order_id, ID, description: "The order being paid right now, while the status is PAYING"
    field :invoice_code, String, description: "For an accepted quote: the address of its invoice"
    field :answered_by, String, description: "The name given when a quote was accepted"

    %i[merchant_address merchant_tax_number customer_email customer_address note paying_order_id invoice_code
       answered_by].each { |name| define_method(name) { object[name.to_s].presence } }
    %i[subtotal total minimum paid remaining due_now refunded].each do |name|
      define_method(name) { money("#{name}_minor") }
    end

    def quote = object.kind == :INVOICE_KIND_QUOTE
    def deposit = object.deposit_minor.zero? ? nil : money("deposit_minor")
    def lines = parts(object.lines)
    def taxes = TaxAmountType.of(object.taxes, object.currency)
    def payments = parts(object.payments)

    private

    def parts(rows) = rows.map { InvoiceParts::Row.new(row: it, currency: object.currency) }
    def money(field) = Jwallet::Core::V1::Money.new(amount_minor: object[field], currency: object.currency)
  end
end
