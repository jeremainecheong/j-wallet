# frozen_string_literal: true

module Jwallet
  module Mailer
    class Notifications
      # What a shop hears about the invoices and quotes it sent. What its
      # customers get is queued by core, when the shop sends it.
      module InvoiceNews
        HANDLERS = {
          "invoice.part_paid" => :customer_paid_invoice,
          "invoice.paid" => :customer_paid_invoice,
          "quote.accepted" => :quote_answered,
          "quote.declined" => :quote_answered
        }.freeze

        private

        # A payment the shop recorded itself is no news to it.
        def customer_paid_invoice(payload, _at)
          order_id = payload["order_id"] or return
          about_invoice(payload, "customer_paid_invoice", order_id, amount_minor: payload.fetch("amount"))
        end

        def quote_answered(payload, _at)
          quote = payload.fetch("invoice")
          about_invoice(payload, "quote_answered", quote.fetch("id"), accepted: quote["status"] == "accepted",
                                                                      amount_minor: quote.fetch("total"))
        end

        def about_invoice(payload, template, record_id, **data)
          invoice = payload.fetch("invoice")
          write_to_merchant(payload, template, record_id, number: invoice["number"], customer: invoice["customer_name"],
                                                          invoice_id: invoice["id"], remaining_minor: invoice["amount_remaining"],
                                                          currency: invoice["currency"].upcase, **data)
        end
      end
    end
  end
end
