# frozen_string_literal: true

module Invoices
  # Emails that ask again: three days before an invoice is due, on the day,
  # and 3, 7 and 14 days after, at nine in the morning where the shop is. Then
  # it is left to people. A shop can also send one itself, once a day.
  module Reminders
    DAYS = [-3, 0, 3, 7, 14].freeze
    # The first of those moments still ahead, and at least a day after the
    # customer last heard. Being late (an outage, a changed date) never sends two at once.
    NEXT = <<~SQL.freeze
      SELECT min(at) FROM (
        SELECT ((i.due_on + d)::TIMESTAMP + INTERVAL '9 hours') AT TIME ZONE m.time_zone AS at,
               GREATEST(now(), GREATEST(i.sent_at, COALESCE(i.reminded_at, i.sent_at)) + INTERVAL '20 hours') AS earliest
          FROM orders.invoices AS i JOIN onboarding.merchants AS m ON m.id = i.merchant_id,
               unnest(ARRAY[#{DAYS.join(', ')}]) AS d
         WHERE i.id = ?) AS moments
       WHERE at > earliest
    SQL
    BUSY = 3_600
    BATCH = 200

    module_function

    # Sets when the next one goes out. Call it when anything it depends on changed.
    def plan!(db, row)
      open = row[:kind] == "INVOICE" && row[:remind] && row[:sent_at] && !row[:paid_at] && !row[:cancelled_at] &&
             !row[:customer_email].empty?
      at = open ? db.fetch(NEXT, row[:id]).get : nil
      db[TABLE].where(id: row[:id]).update(next_reminder_at: at)
    end

    # The shop asks again now, for an invoice or a quote.
    def send_now(db, merchant_id:, id:)
      Jwallet::Shared::Db.transaction(db) do
        row = View.lock!(db, merchant_id:, id:)
        check!(row)
        remind!(db, row)
      end
      Invoices.find!(db, merchant_id:, id:)
    end

    # Sends those that are due, each in a transaction of its own. Safe to run
    # twice at once. Returns how many it looked at.
    def run(db, limit: BATCH)
      due = db[TABLE].where { next_reminder_at <= Sequel.lit("now()") }.order(:next_reminder_at).limit(limit).select_map(:id)
      due.each do |id|
        Jwallet::Shared::Db.transaction(db) do
          row = View.lock!(db, id:)
          act(db, row) if row[:next_reminder_at] && row[:next_reminder_at] <= Time.now
        end
      end
      due.size
    end

    # --- private ---

    def act(db, row)
      case Invoices.status(row)
      when "PAYING" then db[TABLE].where(id: row[:id]).update(next_reminder_at: Time.now + BUSY)
      when "SENT", "VIEWED", "PART_PAID", "OVERDUE" then in_question?(db, row) ? plan!(db, row) : remind!(db, row)
      else plan!(db, row)
      end
    end

    # Money went back, or the customer is disputing a payment: whatever is
    # going on, an automatic email will not help.
    def in_question?(db, row)
      orders = View.orders(db, row[:id])
      return true if orders.any? { it[:refunded].positive? }

      payments = orders.flat_map { Payments.succeeded_for_order(db, it[:id]) }.map { it[:id] }
      payments.any? && !Disputes.refund_blocker(db, payments).nil?
    end

    def remind!(db, row)
      number = row[:reminders] + 1
      sent = db[TABLE].where(id: row[:id]).returning.update(reminders: number, reminded_at: Sequel::CURRENT_TIMESTAMP).first
      Delivery.mail(db, sent, "#{row[:kind].downcase}_reminder", key: "invoice_reminder/#{number}")
      plan!(db, sent)
    end

    def check!(row)
      View.refuse!(row, "invoice_not_sent") if row[:sent_at].nil?
      state = Invoices.status(row)
      View.refuse!(row, "invoice_#{state.downcase}") unless %w[SENT VIEWED PART_PAID OVERDUE].include?(state)
      raise InvalidRequest, "there is no email address to send a reminder to" if row[:customer_email].empty?

      last = [row[:sent_at], row[:reminded_at]].compact.max
      return if last < Time.now - 86_400

      raise Refused.new("they heard from you in the last 24 hours", code: "invoice_reminded_recently")
    end
    private_class_method :act, :in_question?, :remind!, :check!
  end
end
