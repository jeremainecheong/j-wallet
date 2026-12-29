# frozen_string_literal: true

module Jwallet
  module Mailer
    # Invoices and quotes that shops send. Customers get theirs whatever they
    # chose before: the shop is asking them for something. Not the invoices
    # that shops get from us (merchants.rb).
    module Templates
      INVOICE_NEEDS = %w[merchant number code customer amount_minor due_now_minor currency due_on].freeze
      INVOICE_REASON = "%s used jwallet to send you this. Questions about it? Ask them."

      module_function

      def due_on(data) = Format.date("#{data.fetch('due_on')}T00:00:00Z")

      def invoice_rows(data, day)
        rows = [["From", data["merchant"]], ["For", data["customer"]], ["Number", data["number"]], [day, due_on(data)]]
        rows << ["To pay first", money(data, "due_now_minor")] unless data["due_now_minor"] == data["amount_minor"]
        rows
      end

      def invoice_email(data, links, subject:, title:, preview:, button:, day: "Due", text: nil)
        Content.new(
          subject:, preview:, eyebrow: "#{day == 'Due' ? 'Invoice' : 'Quote'} #{data['number']}", title:, amount: money(data),
          blocks: [*([[:text, text]] if text), [:rows, invoice_rows(data, day)],
                   [:button, button, links.invoice(data.fetch("code"))],
                   [:note, "Anyone with this link can open it, so forward it only to people who should see it."]],
          reason: format(INVOICE_REASON, data["merchant"])
        )
      end
      private_class_method :due_on, :invoice_rows, :invoice_email

      define("invoice_sent", "invoices", needs: INVOICE_NEEDS) do |d, links|
        invoice_email(d, links, subject: "Invoice #{d['number']} from #{d['merchant']}", title: "Invoice from #{d['merchant']}",
                                preview: "#{money(d)}, due #{due_on(d)}.", button: "View and pay")
      end

      define("invoice_reminder", "invoices", needs: [*INVOICE_NEEDS, "days_left"]) do |d, links|
        left = d["days_left"]
        what = "invoice #{d['number']} from #{d['merchant']}"
        due = if left.negative? then "was due on #{due_on(d)}"
              else left.zero? ? "is due today" : "is due on #{due_on(d)}"
              end
        invoice_email(d, links, subject: "#{left.negative? ? 'Overdue' : 'Reminder'}: #{what}",
                                title: left.negative? ? "This invoice is overdue" : "A reminder about your invoice",
                                preview: "#{money(d)} #{due}.", button: "View and pay",
                                text: "Your #{what} #{due}. Already paid it another way? Let #{d['merchant']} know, " \
                                      "so they can mark it as paid.")
      end

      define("quote_sent", "invoices", needs: INVOICE_NEEDS) do |d, links|
        invoice_email(d, links, subject: "Quote #{d['number']} from #{d['merchant']}", title: "Quote from #{d['merchant']}",
                                day: "Open until", preview: "#{money(d)}, open until #{due_on(d)}.", button: "View the quote",
                                text: "You can accept or decline it online. You pay nothing until you accept.")
      end

      define("quote_reminder", "invoices", needs: INVOICE_NEEDS) do |d, links|
        invoice_email(d, links, subject: "Reminder: quote #{d['number']} from #{d['merchant']}", day: "Open until",
                                title: "Your quote is still open", preview: "You can accept it until #{due_on(d)}.",
                                button: "View the quote", text: "#{d['merchant']} would like to know if you want to go ahead.")
      end

      # --- To the shop ---

      define("customer_paid_invoice", "invoice_news",
             needs: %w[merchant number customer amount_minor remaining_minor currency invoice_id]) do |d, links|
        left = d["remaining_minor"]
        rows = [["Shop", d["merchant"]], ["Invoice", d["number"]], ["From", d["customer"]],
                ["Left to pay", left.zero? ? "Nothing" : money(d, "remaining_minor")]]
        Content.new(
          subject: "#{d['customer']} paid #{money(d)}",
          preview: "Invoice #{d['number']} is #{left.zero? ? 'paid in full' : 'part paid'}.",
          eyebrow: "Invoice", title: left.zero? ? "Invoice paid in full" : "Part of an invoice was paid", amount: money(d),
          blocks: [[:rows, rows], [:button, "See the invoice", links.shop_invoice(d["invoice_id"])]], reason: MERCHANT_REASON
        )
      end

      define("quote_answered", "invoice_news",
             needs: %w[merchant number customer amount_minor currency invoice_id accepted]) do |d, links|
        answer = d["accepted"] ? "accepted" : "declined"
        text = if d["accepted"] then "We turned it into an invoice and sent it to them."
               else "You could ask what would change their mind, and send a new one."
               end
        Content.new(
          subject: "#{d['customer']} #{answer} your quote", preview: "Quote #{d['number']}, #{money(d)}.",
          eyebrow: "Quote", title: "Quote #{answer}", amount: money(d),
          blocks: [[:text, text], [:rows, [["Shop", d["merchant"]], ["Quote", d["number"]], ["Customer", d["customer"]]]],
                   [:button, "See the quote", links.shop_invoice(d["invoice_id"])]],
          reason: MERCHANT_REASON
        )
      end
    end
  end
end
