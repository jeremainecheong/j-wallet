# frozen_string_literal: true

require "securerandom"

module Invoices
  # Payments that never came through jwallet, as the shop recorded them. They
  # count towards the invoice and nothing else: no order, no ledger entry, no fee.
  module Elsewhere
    TABLE = Sequel[:orders][:invoice_payments_elsewhere]
    METHODS = %w[CASH BANK_TRANSFER CHEQUE OTHER].freeze

    module_function

    # Once per idempotency key. Returns the invoice as Invoices.find! does.
    def record(db, actor:, key:, merchant_id:, id:, amount:, method:, paid_on: nil, recorded_by: nil)
      raise InvalidRequest, "method must be one of #{METHODS.join(', ').downcase}" unless METHODS.include?(method)

      params = { merchant_id:, id:, amount:, method:, paid_on:, recorded_by: }
      Jwallet::Shared::Db.transaction(db) do
        Idempotency.run(db, actor:, operation: "invoices.payment_elsewhere", key:, params:) do
          row = open!(View.lock!(db, merchant_id:, id:))
          left = InvoiceBalance.remaining(row)
          raise InvalidRequest, "amount must be between 1 and #{left}, what is left to pay" unless amount.between?(1, left)

          # An unpaid order would now be for too much.
          free_order!(db, row)
          payment_id = SecureRandom.uuid
          db[TABLE].insert(id: payment_id, invoice_id: id, amount:, method:, paid_on: day(paid_on, row[:today]), recorded_by:)
          InvoiceBalance.add_elsewhere!(db, id, amount)
          { "id" => payment_id }
        end
      end
      Invoices.find!(db, merchant_id:, id:)
    end

    # Takes back a record made by mistake. Doing it twice changes nothing more.
    def remove(db, merchant_id:, id:, payment_id:)
      Jwallet::Shared::Db.transaction(db) do
        row = View.lock!(db, merchant_id:, id:)
        View.refuse!(row, "invoice_#{Invoices.status(row).downcase}") if %w[CANCELLED PAYING].include?(Invoices.status(row))
        found = db[TABLE].where(id: payment_id, invoice_id: id).first if Jwallet::Shared::Ids.uuid?(payment_id)
        raise NotFound, "payment #{payment_id} not found" unless found
        next if found[:removed_at]

        free_order!(db, row)
        db[TABLE].where(id: payment_id).update(removed_at: Sequel::CURRENT_TIMESTAMP)
        Reminders.plan!(db, InvoiceBalance.remove_elsewhere!(db, id, found[:amount]))
      end
      Invoices.find!(db, merchant_id:, id:)
    end

    def of_invoice(db, invoice_id) = db[TABLE].where(invoice_id:, removed_at: nil).order(:paid_on, :created_at).all

    def open!(row)
      raise InvalidRequest, "a quote is accepted, not paid" unless row[:kind] == "INVOICE"

      View.refuse!(row, "invoice_not_sent") if row[:sent_at].nil?
      state = Invoices.status(row)
      View.refuse!(row, "invoice_#{state.downcase}") if %w[PAID PAYING CANCELLED].include?(state)
      row
    end

    def free_order!(db, row)
      return unless row[:order_id]

      Orders.void!(db, row[:order_id], reason: "paid_elsewhere")
      db[Invoices::TABLE].where(id: row[:id]).update(order_id: nil)
    end

    def day(text, today)
      day = text.to_s.empty? ? today : Date.iso8601(text)
      day <= today ? day : raise(InvalidRequest, "paid_on cannot be in the future")
    rescue Date::Error
      raise InvalidRequest, "paid_on must be a date like 2027-01-31"
    end
    private_class_method :open!, :free_order!, :day
  end
end
