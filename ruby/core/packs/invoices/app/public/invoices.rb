# frozen_string_literal: true

require "securerandom"

# Invoices and quotes: what a shop asks a named customer to pay, by a day it
# chooses. A draft can be changed freely. Sending it gives it a number and
# fixes what it says, because the customer now holds a copy.
#
# Here: writing and sending them, and what the shop sees. What the customer
# does is in Invoices::Customer, money taken outside jwallet in
# Invoices::Elsewhere, and reminders in Invoices::Reminders.
#
# Whether an invoice is paid follows from its orders (InvoiceBalance), and its
# status is worked out when read (Invoices.status), so neither can go stale.
module Invoices
  TABLE = InvoiceBalance::TABLE
  SETTINGS = Sequel[:orders][:invoice_settings]
  KINDS = %w[INVOICE QUOTE].freeze
  # Every invoice is in this currency until merchants have one of their own.
  CURRENCY = "USD"
  MIN_AMOUNT = PaymentLinks::MIN_AMOUNT
  MAX_TOTAL = PaymentLinks::MAX_AMOUNT
  # Invoices and quotes one shop may send in 24 hours, so a stolen account
  # cannot turn jwallet into a way to mail strangers.
  MAX_SENT_PER_DAY = 200
  FILTERS = %w[all draft unpaid overdue paid cancelled].freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  # The invoice is past the point where this can be done to it. code says why.
  class Refused < StandardError
    attr_reader :code

    def initialize(message, code:)
      super(message)
      @code = code
    end
  end

  module_function

  # Starts a draft once per idempotency key. Returns its id. fields: see
  # Draft.values!.
  def create(db, actor:, key:, merchant_id:, kind:, fields:, created_by: nil)
    raise InvalidRequest, "kind must be INVOICE or QUOTE" unless KINDS.include?(kind)

    params = { merchant_id:, kind:, fields:, created_by: }
    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "invoices.create", key:, params:) do
        merchant = Merchants.find!(db, merchant_id)
        Features.require!("invoices", merchant_id)
        id = SecureRandom.uuid
        db[TABLE].insert(id:, code: new_code, merchant_id: merchant[:id], kind:, currency: CURRENCY, created_by:,
                         **Draft.values!(db, merchant, kind, fields))
        { "id" => id }
      end
    end.fetch("id")
  end

  # Replaces what a draft says. Returns the invoice as find! does.
  def update(db, merchant_id:, id:, fields:)
    Jwallet::Shared::Db.transaction(db) do
      row = View.lock!(db, merchant_id:, id:)
      View.refuse!(row, "invoice_already_sent") unless row[:sent_at].nil?
      db[TABLE].where(id:).update(Draft.values!(db, Merchants.find!(db, merchant_id), row[:kind], fields))
    end
    find!(db, merchant_id:, id:)
  end

  # Drops a draft. A sent one is cancelled instead, and keeps its number.
  def discard(db, merchant_id:, id:)
    Jwallet::Shared::Db.transaction(db) do
      row = View.lock!(db, merchant_id:, id:)
      View.refuse!(row, "invoice_already_sent") unless row[:sent_at].nil?
      db[TABLE].where(id:).delete
    end
  end

  # Gives a draft its number and mails it, unless the shop hands over the
  # address itself (email: false). Sending twice sends once.
  def send_out(db, merchant_id:, id:, email: true)
    Jwallet::Shared::Db.transaction(db) do
      row = View.lock!(db, merchant_id:, id:)
      Delivery.send!(db, row, email:) if row[:sent_at].nil?
    end
    find!(db, merchant_id:, id:)
  end

  # Makes sure nobody can pay or accept it any more. What was paid stays paid;
  # refund it from its order. Refused while a payment is under way.
  def cancel(db, merchant_id:, id:)
    Jwallet::Shared::Db.transaction(db) do
      row = View.lock!(db, merchant_id:, id:)
      next if row[:cancelled_at]

      state = status(row)
      View.refuse!(row, "invoice_not_sent") if state == "DRAFT"
      View.refuse!(row, "invoice_#{state.downcase}") if %w[PAID PAYING ACCEPTED].include?(state)
      Orders.void!(db, row[:order_id], reason: "invoice_cancelled") if row[:order_id]
      gone = db[TABLE].where(id:).returning
                      .update(cancelled_at: Sequel::CURRENT_TIMESTAMP, order_id: nil, next_reminder_at: nil).first
      InvoiceBalance.publish(db, "#{row[:kind].downcase}.cancelled", gone)
    end
    find!(db, merchant_id:, id:)
  end

  # After sending, only the day and whether to remind can change. nil leaves
  # one alone.
  def reschedule(db, merchant_id:, id:, due_on: nil, remind: nil)
    Jwallet::Shared::Db.transaction(db) do
      row = View.lock!(db, merchant_id:, id:)
      View.refuse!(row, "invoice_not_sent") if row[:sent_at].nil?
      View.refuse!(row, "invoice_#{status(row).downcase}") if settled?(row)
      changes = { due_on: due_on && Draft.day!(due_on, from: row[:today]), remind: }.compact
      row = db[TABLE].where(id:).returning.update(changes).first unless changes.empty?
      Reminders.plan!(db, row)
    end
    find!(db, merchant_id:, id:)
  end

  # One merchant's own invoice with its payments. Another merchant's is
  # reported as missing.
  def find!(db, merchant_id:, id:) = View.find!(db, merchant_id:, id:)

  # Newest first. Returns [rows, has_more].
  def list(db, merchant_id:, kind: "INVOICE", filter: "all", search: "", limit: 20, starting_after: nil)
    View.list(db, merchant_id:, kind:, filter:, search:, limit:, starting_after:)
  end

  # What a shop is owed: {unpaid:, overdue:, collected: (the last 30 days)},
  # each {count:, amount:}.
  def summary(db, merchant_id:) = View.summary(db, merchant_id:)

  # DRAFT, SENT, VIEWED, CANCELLED, and then for an invoice PART_PAID, PAYING,
  # OVERDUE, PAID; for a quote ACCEPTED, DECLINED, EXPIRED. row comes from View.
  def status(row)
    return "CANCELLED" if row[:cancelled_at]
    return "DRAFT" if row[:sent_at].nil?

    row[:kind] == "QUOTE" ? quote_status(row) : invoice_status(row)
  end

  def quote_status(row) = row[:answer] || (late?(row) ? "EXPIRED" : seen(row))

  def invoice_status(row)
    return "PAID" if row[:paid_at]
    return "PAYING" if row[:order_status] == "APPROVED"
    return "OVERDUE" if late?(row)

    InvoiceBalance.collected(row).positive? ? "PART_PAID" : seen(row)
  end

  def late?(row) = row[:due_on] < row[:today]
  def seen(row) = row[:viewed_at] ? "VIEWED" : "SENT"

  # The quote an invoice came from, or the invoice an accepted quote became.
  def counterpart(db, row)
    return { quote_id: row[:quote_id].to_s } if row[:kind] == "INVOICE"
    return {} unless row[:answer] == "ACCEPTED"

    made = db[TABLE].where(quote_id: row[:id]).first
    { invoice_id: made[:id], invoice_code: made[:code] }
  end

  # Whether the shop can take payments at the moment.
  def payable?(db, merchant)
    merchant[:status] == "ACTIVE" && Onboarding.status(db, merchant[:id])["eligibility"].fetch("accept_payments")["eligible"]
  end

  # Nothing more can happen to it.
  def settled?(row) = %w[CANCELLED PAID ACCEPTED DECLINED].include?(status(row))

  # What the customer is asked for first: the rest of the deposit, else
  # everything that is left.
  def due_now(row)
    left = InvoiceBalance.remaining(row)
    deposit = row[:deposit].to_i - InvoiceBalance.collected(row)
    deposit.positive? ? deposit : left
  end

  def settings(db, merchant_id:)
    merchant = Merchants.find!(db, merchant_id)
    saved = db[SETTINGS].where(merchant_id: merchant[:id]).first || { address: "", note: "", due_days: 14, remind: true }
    { **saved, merchant_id: merchant[:id], today: today(db, merchant) }
  end

  def save_settings(db, merchant_id:, address:, note:, due_days:, remind:)
    raise InvalidRequest, "due_days must be between 0 and #{Draft::MAX_DAYS}" unless due_days.between?(0, Draft::MAX_DAYS)

    merchant = Merchants.find!(db, merchant_id)
    values = { address: Draft.lines_of_text!("address", address, Draft::MAX_ADDRESS),
               note: Draft.lines_of_text!("note", note, Draft::MAX_NOTE), due_days:, remind: }
    db[SETTINGS].insert_conflict(target: :merchant_id, update: values).insert(merchant_id: merchant[:id], **values)
    settings(db, merchant_id:)
  end

  # The date where the shop is.
  def today(db, merchant) = db.get(Sequel.lit("(now() AT TIME ZONE ?)::DATE", merchant[:time_zone]))

  # Too long to guess: the page names a customer.
  def new_code = Array.new(20) { PaymentLinks::CODE_ALPHABET.sample(random: SecureRandom) }.join
  private_class_method :quote_status, :invoice_status, :late?, :seen
end
