# frozen_string_literal: true

# What has been paid towards an invoice. The invoices pack owns everything
# else about them; this part sits beside Orders because an order that
# completes must count towards its invoice in the same transaction.
#
# Locks go order, then invoice, everywhere.
module InvoiceBalance
  TABLE = Sequel[:orders][:invoices]
  EVENTS = ["invoice.sent", "invoice.part_paid", "invoice.paid", "invoice.cancelled",
            "quote.sent", "quote.accepted", "quote.declined", "quote.cancelled"].freeze

  module_function

  # The locked order was just paid.
  def add_order!(db, order)
    return unless order[:invoice_id]

    amount = order[:amount]
    add!(db, order[:invoice_id], { amount:, order_id: order[:id] }, order_id: nil, paid: Sequel[:paid] + amount)
  end

  # The shop was paid some other way. The caller holds the invoice's lock.
  def add_elsewhere!(db, invoice_id, amount)
    add!(db, invoice_id, { amount: }, paid_elsewhere: Sequel[:paid_elsewhere] + amount)
  end

  # Such a record was a mistake. Returns the row.
  def remove_elsewhere!(db, invoice_id, amount)
    Jwallet::Shared::Db.require_transaction!(db)
    db[TABLE].where(id: invoice_id).returning
             .update(paid_elsewhere: Sequel[:paid_elsewhere] - amount, paid_at: nil).first
  end

  def collected(row) = row[:paid] + row[:paid_elsewhere]
  def remaining(row) = row[:total] - collected(row)

  # Every event about an invoice or a quote goes out keyed by its id, with
  # merchant_id at the top level for routing (webhook_dispatcher). What
  # happened is also its status: "invoice.part_paid".
  def publish(db, event_type, row, **extra)
    raise ArgumentError, "unknown event #{event_type}" unless EVENTS.include?(event_type)

    about = { merchant_id: row[:merchant_id], invoice: event_object(row, event_type.split(".").last) }
    Jwallet::Shared::Outbox.append(db, topic: Orders::EVENTS_TOPIC, partition_key: row[:id], event_type:,
                                       payload: { **about, **extra })
  end

  def event_object(row, status)
    {
      "id" => row[:id], "object" => "invoice", "kind" => row[:kind].downcase, "status" => status, "number" => row[:number],
      "customer_name" => row[:customer_name],
      "customer_email" => row[:customer_email].empty? ? nil : row[:customer_email], "currency" => row[:currency].downcase,
      "total" => row[:total], "amount_paid" => collected(row), "amount_remaining" => remaining(row),
      "due_on" => row[:due_on].iso8601, "created" => row[:created_at].to_i
    }
  end

  # payment: what the event says about it.
  def add!(db, invoice_id, payment, **changes)
    Jwallet::Shared::Db.require_transaction!(db)
    row = db[TABLE].where(id: invoice_id).returning.update(changes).first
    if remaining(row).zero?
      row = db[TABLE].where(id: invoice_id).returning.update(paid_at: Sequel::CURRENT_TIMESTAMP, next_reminder_at: nil).first
    end
    publish(db, row[:paid_at] ? "invoice.paid" : "invoice.part_paid", row, **payment)
    row
  end
  private_class_method :add!, :event_object
end
