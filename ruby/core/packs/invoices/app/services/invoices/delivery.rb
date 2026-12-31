# frozen_string_literal: true

module Invoices
  # The moment a draft becomes something the customer holds, and the emails
  # that carry it. Runs inside the caller's transaction, which holds the
  # invoice's lock.
  module Delivery
    NUMBERS = Sequel[:orders][:invoice_numbers]
    PREFIXES = { "INVOICE" => "INV", "QUOTE" => "QUO" }.freeze

    module_function

    def send!(db, row, email:)
      merchant = Merchants.lock_payable!(db, row[:merchant_id])
      Features.require!("invoices", row[:merchant_id])
      if email && row[:customer_email].empty?
        raise InvalidRequest,
              "add the customer's email address, or share the address yourself"
      end

      sent = number!(db, row, due_on: Draft.day!(row[:due_on].iso8601, from: row[:today]), issued_on: row[:today],
                              **Draft.reprice!(db, merchant, row))
      # After taking a number, which makes sendings of one shop take turns.
      not_too_many!(db, row[:merchant_id])
      Reminders.plan!(db, sent)
      mail(db, sent, "#{row[:kind].downcase}_sent") if email
      InvoiceBalance.publish(db, "#{row[:kind].downcase}.sent", sent)
      sent
    end

    # Gives the row its number. One counter per shop, so numbers have no gaps:
    # a sending that fails gives its number back. Returns the row.
    def number!(db, row, **columns)
      last = db[NUMBERS].insert_conflict(target: %i[merchant_id kind], update: { last: Sequel[:invoice_numbers][:last] + 1 })
                        .returning(:last).insert(merchant_id: row[:merchant_id], kind: row[:kind], last: 1).first.fetch(:last)
      number = format("%<prefix>s-%<last>04d", prefix: PREFIXES.fetch(row[:kind]), last:)
      db[TABLE].where(id: row[:id]).returning.update(number:, sent_at: Sequel::CURRENT_TIMESTAMP, **columns).first
    end

    # key names the email: the same one is never queued twice.
    def mail(db, row, template, key: template)
      return if row[:customer_email].empty?

      Jwallet::Mailer.enqueue(db, template:, to: row[:customer_email], dedupe_key: "#{key}/#{row[:id]}", data: contents(db, row))
    end

    def contents(db, row)
      merchant = Merchants.find!(db, row[:merchant_id])
      { merchant: merchant[:name], number: row[:number], code: row[:code], customer: row[:customer_name],
        amount_minor: InvoiceBalance.remaining(row), due_now_minor: Invoices.due_now(row), currency: row[:currency],
        due_on: row[:due_on].iso8601, days_left: (row[:due_on] - today(db, merchant)).to_i }
    end

    def today(db, merchant) = db.get(Sequel.lit("(now() AT TIME ZONE ?)::DATE", merchant[:time_zone]))

    def not_too_many!(db, merchant_id)
      today = db[TABLE].where(merchant_id:).where(Sequel.lit("sent_at > now() - INTERVAL '24 hours'")).count
      return if today <= MAX_SENT_PER_DAY

      raise Refused.new("you have sent #{MAX_SENT_PER_DAY} in the last day, the most we allow; try again tomorrow",
                        code: "invoice_limit_reached")
    end
    private_class_method :contents, :today, :not_too_many!
  end
end
