# frozen_string_literal: true

require "securerandom"

# Orders: what a merchant asked a buyer to pay. Payments execute them; this
# pack owns their state (CREATED -> COMPLETED, or VOIDED).
module Orders
  TABLE = Sequel[:orders][:orders]
  EVENTS_TOPIC = "jwallet.payments.v1"
  INTENTS = %w[CAPTURE AUTHORIZE].freeze

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # The order is not in a state that can be paid (already paid, voided).
  class NotPayable < StandardError; end

  module_function

  # Creates an order once per idempotency key. Returns the order as a Hash
  # with string keys.
  def create(db, actor:, key:, merchant_id:, intent:, amount:, merchant_reference: "")
    raise InvalidRequest, "intent must be one of #{INTENTS.join(', ')}" unless INTENTS.include?(intent)
    raise InvalidRequest, "amount must be positive" unless amount.positive?

    params = { merchant_id:, intent:, amount_minor: amount.amount_minor, currency: amount.currency, merchant_reference: }
    Jwallet::Shared::Db.transaction(db) do
      Idempotency.run(db, actor:, operation: "orders.create", key:, params:) do
        merchant = Merchants.lock_active!(db, Merchants.find!(db, merchant_id)[:id])
        order_id = SecureRandom.uuid
        db[TABLE].insert(id: order_id, merchant_id: merchant[:id], intent:, amount: amount.amount_minor,
                         currency: amount.currency, merchant_reference:)
        to_h(find!(db, order_id))
      end
    end
  end

  def find!(db, order_id)
    raise NotFound, "order #{order_id} not found" unless Jwallet::Shared::Ids.uuid?(order_id)

    db[TABLE].where(id: order_id).first or raise NotFound, "order #{order_id} not found"
  end

  # For use inside the transaction that pays the order. Takes an exclusive
  # lock on the order row, so two payments for one order queue and the second
  # sees COMPLETED, then checks the order can be paid. Returns the row.
  def lock_for_payment!(db, order_id)
    Jwallet::Shared::Db.require_transaction!(db)
    raise NotFound, "order #{order_id} not found" unless Jwallet::Shared::Ids.uuid?(order_id)

    order = db[TABLE].where(id: order_id).for_update.first or raise NotFound, "order #{order_id} not found"
    raise NotPayable, "order #{order_id} is #{order[:status]}" unless order[:status] == "CREATED"

    order
  end

  # Marks a locked order paid. Must run in the same transaction as the payment.
  def complete!(db, order_id, payment_id:)
    Jwallet::Shared::Db.require_transaction!(db)
    db[TABLE].where(id: order_id, status: "CREATED").update(status: "COMPLETED", completed_at: Sequel::CURRENT_TIMESTAMP) == 1 or
      raise NotPayable, "order #{order_id} changed while being paid"
    Jwallet::Shared::Outbox.append(db, topic: EVENTS_TOPIC, partition_key: order_id, event_type: "order.completed",
                                       payload: { order_id:, payment_id: })
  end

  def to_h(row)
    {
      "id" => row[:id], "merchant_id" => row[:merchant_id], "intent" => row[:intent], "amount_minor" => row[:amount],
      "currency" => row[:currency], "status" => row[:status], "merchant_reference" => row[:merchant_reference]
    }
  end
end
