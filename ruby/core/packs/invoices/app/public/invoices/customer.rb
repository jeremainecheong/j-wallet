# frozen_string_literal: true

require "securerandom"

module Invoices
  # What the person who was sent the address can do: read it, pay it, and
  # accept or decline a quote. The address itself is the only key.
  module Customer
    MAX_NAME = 80

    module_function

    # A draft has no address yet. The first look tells the shop it was seen.
    def resolve(db, code:)
      row = View.find_by_code!(db, code)
      return row if row[:viewed_at]

      db[TABLE].where(id: row[:id], viewed_at: nil).update(viewed_at: Sequel::CURRENT_TIMESTAMP)
      row.merge(viewed_at: Time.now)
    end

    # The customer decided to pay amount: the order to pay. Asking again for
    # the same amount gives the same order, so it needs no key.
    #
    # Only one order of an invoice can be paid at any time. Choosing another
    # amount voids the unpaid one, and while a card is being charged there is
    # no other, so two people with the address cannot pay it twice.
    def open_order(db, code:, amount:)
      Jwallet::Shared::Db.transaction(db) do
        row = payable!(View.lock!(db, code: code.to_s.downcase))
        check_amount!(row, amount)
        current = row[:order_id] && Orders.find!(db, row[:order_id])
        next current if current && current[:status] == "CREATED" && current[:amount] == amount

        Orders.void!(db, current[:id], reason: "amount_changed") if current
        order = Orders.create_within(db, merchant_id: row[:merchant_id], intent: "CAPTURE", invoice_id: row[:id],
                                         amount: Jwallet::Shared::Money.new(amount_minor: amount, currency: row[:currency]),
                                         merchant_reference: reference(row, amount), lines: lines(db, row, amount))
        db[TABLE].where(id: row[:id]).update(order_id: order[:id])
        order
      end
    end

    # Accepts a quote and turns it into an invoice for the same thing, already
    # sent. Returns the invoice as resolve does. Accepting twice returns it again.
    def accept(db, code:, name:)
      name = Draft.name!("your name", name)[0, MAX_NAME]
      made = Jwallet::Shared::Db.transaction(db) do
        quote = View.lock!(db, code: code.to_s.downcase)
        earlier = db[TABLE].where(quote_id: quote[:id]).get(:code)
        next earlier if earlier

        open_quote!(quote)
        answer!(db, quote, "ACCEPTED", name)
        invoice!(db, quote)
      end
      View.find_by_code!(db, made)
    end

    def decline(db, code:)
      Jwallet::Shared::Db.transaction(db) do
        quote = View.lock!(db, code: code.to_s.downcase)
        next if quote[:answer] == "DECLINED"

        open_quote!(quote)
        answer!(db, quote, "DECLINED", "")
      end
      resolve(db, code:)
    end

    # --- private ---

    def payable!(row)
      raise NotFound, "invoice not found" if row[:sent_at].nil? || row[:kind] != "INVOICE"

      state = Invoices.status(row)
      View.refuse!(row, "invoice_#{state.downcase}") if %w[PAID PAYING CANCELLED].include?(state)
      row
    end

    # Everything, or what is asked for first; any other part only when the
    # shop allows it, and never one that leaves less than a card can pay.
    def check_amount!(row, amount)
      left = InvoiceBalance.remaining(row)
      return if [left, Invoices.due_now(row)].include?(amount)

      raise InvalidRequest, "amount must be #{left}, what is left to pay" unless row[:part_payments]

      most = left - MIN_AMOUNT
      return if amount.between?(MIN_AMOUNT, most)

      raise InvalidRequest, "amount must be #{left}, or between #{MIN_AMOUNT} and #{most}"
    end

    def reference(row, amount)
      return "Invoice #{row[:number]}" if amount == row[:total]
      return "Invoice #{row[:number]}, deposit" if amount == row[:deposit] && InvoiceBalance.collected(row).zero?

      "Invoice #{row[:number]}, #{amount == InvoiceBalance.remaining(row) ? 'the rest' : 'part payment'}"
    end

    # This payment's share of what was sold, for tax and sales reports.
    def lines(db, row, amount)
      whole = row[:lines].map { it["sold_as"].transform_keys(&:to_sym) }
      earlier = db[Orders::TABLE].where(invoice_id: row[:id], status: "COMPLETED").order(:completed_at, :id).select_map(:amount)
      Shares.of(whole, earlier, amount)
    end

    def open_quote!(quote)
      raise NotFound, "quote not found" if quote[:sent_at].nil? || quote[:kind] != "QUOTE"

      state = Invoices.status(quote)
      View.refuse!(quote, "invoice_#{state.downcase}") unless %w[SENT VIEWED].include?(state)
    end

    def answer!(db, quote, answer, name)
      row = db[TABLE].where(id: quote[:id]).returning
                     .update(answer:, answered_by: name, answered_at: Sequel::CURRENT_TIMESTAMP).first
      InvoiceBalance.publish(db, "quote.#{answer.downcase}", row)
    end

    COPIED = %i[merchant_id customer_name customer_email customer_address lines taxes currency subtotal tax tax_inclusive total
                deposit part_payments note remind created_by].freeze

    # Returns the new invoice's code.
    def invoice!(db, quote)
      Merchants.lock_payable!(db, quote[:merchant_id])
      copied = quote.slice(*COPIED)
      %i[lines taxes].each { |name| copied[name] = Sequel.cast(JSON.generate(copied[name]), :jsonb) }
      due_on = quote[:today] + quote[:due_days]
      row = { id: SecureRandom.uuid, code: Invoices.new_code, kind: "INVOICE", quote_id: quote[:id], due_on:, **copied }
      db[TABLE].insert(row)
      sent = Delivery.number!(db, row, issued_on: quote[:today], viewed_at: Sequel::CURRENT_TIMESTAMP)
      Reminders.plan!(db, sent)
      Delivery.mail(db, sent, "invoice_sent")
      InvoiceBalance.publish(db, "invoice.sent", sent, quote: quote[:id])
      sent[:code]
    end
    private_class_method :payable!, :check_amount!, :reference, :lines, :open_quote!, :answer!, :invoice!
  end
end
