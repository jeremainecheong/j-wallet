# frozen_string_literal: true

module Types
  # Mirrors jwallet.core.v1.InvoiceStatus, but for drafts, which no customer sees.
  class InvoiceStatusEnum < BaseEnum
    graphql_name "InvoiceStatus"

    value "SENT", "It was sent", value: :INVOICE_STATUS_SENT
    value "VIEWED", "The customer opened it", value: :INVOICE_STATUS_VIEWED
    value "PART_PAID", "Some of it is paid", value: :INVOICE_STATUS_PART_PAID
    value "PAYING", "A payment is under way", value: :INVOICE_STATUS_PAYING
    value "OVERDUE", "Its due date has passed", value: :INVOICE_STATUS_OVERDUE
    value "PAID", "It is paid in full", value: :INVOICE_STATUS_PAID
    value "CANCELLED", "The shop cancelled it", value: :INVOICE_STATUS_CANCELLED
    value "ACCEPTED", "A quote: the customer said yes", value: :INVOICE_STATUS_ACCEPTED
    value "DECLINED", "A quote: the customer said no", value: :INVOICE_STATUS_DECLINED
    value "EXPIRED", "A quote: its last day has passed", value: :INVOICE_STATUS_EXPIRED
  end
end
