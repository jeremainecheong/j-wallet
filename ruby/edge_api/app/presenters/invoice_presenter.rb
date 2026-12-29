# frozen_string_literal: true

# The merchant-facing invoice resource, for invoices and quotes.
module InvoicePresenter
  TIMES = %w[sent_at viewed_at paid_at cancelled_at answered_at reminded_at next_reminder_at].freeze

  module_function

  def call(invoice)
    draft = invoice.status == :INVOICE_STATUS_DRAFT
    {
      "id" => invoice.id, "object" => "invoice", "kind" => word(invoice.kind, "INVOICE_KIND_"),
      "status" => word(invoice.status, "INVOICE_STATUS_"), "number" => invoice.number.presence,
      # The customer's page. There is nothing at it until the invoice is sent.
      "url" => (url(invoice.code) unless draft),
      **written(invoice),
      "lines" => invoice.lines.map { line(it) }, "taxes" => TaxPresenter.amounts(invoice.taxes),
      **amounts(invoice),
      "issued_on" => invoice.issued_on.presence,
      "due_on" => invoice.due_on, **answer(invoice),
      "reminders" => invoice.reminders,
      "payments" => invoice.payments.map { payment(it) },
      "created" => invoice.created_at.seconds, **TIMES.to_h { [it, invoice[it]&.seconds] }
    }
  end

  # A quote knows its invoice and the invoice its quote.
  def answer(invoice)
    { "due_days" => (invoice.due_days if invoice.kind == :INVOICE_KIND_QUOTE), "answered_by" => invoice.answered_by.presence,
      "quote" => invoice.quote_id.presence, "invoice" => invoice.invoice_id.presence }
  end

  def written(invoice)
    { "customer_name" => invoice.customer_name, "customer_email" => invoice.customer_email.presence,
      "customer_address" => invoice.customer_address, "note" => invoice.note, "part_payments" => invoice.part_payments,
      "remind" => invoice.remind }
  end

  def amounts(invoice)
    {
      "currency" => invoice.currency.downcase, "subtotal" => invoice.subtotal_minor, "tax" => invoice.tax_minor,
      "tax_inclusive" => invoice.tax_inclusive, "total" => invoice.total_minor, "deposit" => invoice.deposit_minor.nonzero?,
      "amount_paid" => invoice.paid_minor, "amount_remaining" => invoice.remaining_minor,
      "amount_due_now" => invoice.due_now_minor, "amount_refunded" => invoice.refunded_minor
    }
  end

  def line(line)
    { "name" => line.name, "quantity" => line.quantity, "price" => line.price_minor, "tax_rate" => line.tax_rate_id.presence,
      "amount" => line.amount_minor, "tax" => line.tax_minor }
  end

  # An online payment's id is its order's, a recorded one's its own.
  def payment(payment)
    { "id" => payment.id, "order" => (payment.id unless payment.by_hand), "amount" => payment.amount_minor,
      "method" => payment["method"].downcase, "paid_at" => payment.paid_at, "amount_refunded" => payment.refunded_minor }
  end

  def url(code) = URI.join(ENV.fetch("PAYMENT_LINK_BASE_URL", "http://localhost:3000/pay"), "/i/#{code}").to_s

  # What the shop wrote, to change a part of it.
  def draft(invoice)
    lines = invoice.lines.map do |line|
      Jwallet::Core::V1::InvoiceLine.new(name: line.name, quantity: line.quantity, price_minor: line.price_minor,
                                         tax_rate_id: line.tax_rate_id)
    end
    { lines:, **%i[customer_name customer_email customer_address deposit_minor part_payments note due_on due_days remind]
      .to_h { [it, invoice.public_send(it)] } }
  end

  def word(value, prefix) = value.to_s.delete_prefix(prefix).downcase
end
