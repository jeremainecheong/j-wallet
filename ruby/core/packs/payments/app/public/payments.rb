# frozen_string_literal: true

# Payment execution: orders paid from a buyer's wallet balance (here) or by
# card through Stripe (Payments::CardPayments), and card money settling in
# the platform's Stripe balance (Payments::StripeSettlements).
module Payments
  TABLE = Sequel[:payments][:payments]
  EVENTS_TOPIC = "jwallet.payments.v1"

  class InvalidRequest < StandardError; end
  class NotFound < StandardError; end

  module_function

  # Pays a CREATED order in full from a wallet, once per idempotency key.
  # Returns {"payment_id", "journal_id", "order_id", "fee_minor"}.
  def pay_with_wallet(db, actor:, key:, order_id:, wallet_id:)
    WalletPayment.new(db).call(actor:, key:, order_id:, wallet_id:)
  end

  # The payment with its order's merchant_id, for reading.
  def find!(db, payment_id)
    with_merchant(db, db[TABLE].where(id: payment_id), payment_id)
  end

  # For use inside the transaction that refunds the payment. Takes an
  # exclusive lock on the payment row, so refunds of one payment queue and
  # each sees what the others refunded. Only a captured (SUCCEEDED) payment
  # can be refunded; an uncaptured authorization has no payment and is voided
  # instead. Returns the row with its order's merchant_id.
  def lock_for_refund!(db, payment_id)
    Jwallet::Shared::Db.require_transaction!(db)
    payment = with_merchant(db, db[TABLE].where(id: payment_id).for_update, payment_id)
    unless payment[:status] == "SUCCEEDED"
      raise Refunds::NotRefundable, "payment #{payment_id} is #{payment[:status]}, not captured"
    end

    payment
  end

  def with_merchant(db, dataset, payment_id)
    raise NotFound, "payment #{payment_id} not found" unless Jwallet::Shared::Ids.uuid?(payment_id)

    payment = dataset.first or raise NotFound, "payment #{payment_id} not found"
    payment.merge(merchant_id: Orders.find!(db, payment[:order_id])[:merchant_id])
  end
  private_class_method :with_merchant

  # Locks every captured payment of an order for refunding, card legs first
  # (a split order has a CARD and a WALLET payment), in id order within a
  # method so concurrent refunds take the locks in the same order. Returns the
  # rows with merchant_id; empty if the order has no captured payment.
  def lock_order_for_refund!(db, order_id)
    Jwallet::Shared::Db.require_transaction!(db)
    raise NotFound, "order #{order_id} not found" unless Jwallet::Shared::Ids.uuid?(order_id)

    ids = db[TABLE].where(order_id:, status: "SUCCEEDED").order(:id).select_map(%i[id method])
    ids.sort_by { |id, method| [method == "CARD" ? 0 : 1, id] }.map { |id, _| lock_for_refund!(db, id) }
  end

  # An order's captured payments (one, or two for a split order). Read only.
  def succeeded_for_order(db, order_id)
    db[TABLE].where(order_id:, status: "SUCCEEDED").order(:method, :id).all
  end

  # Order id => id of its captured (SUCCEEDED) payment, for the given orders
  # that have one. Read only.
  def succeeded_by_order(db, order_ids)
    ids = order_ids.select { Jwallet::Shared::Ids.uuid?(it) }
    return {} if ids.empty?

    db[TABLE].where(order_id: ids, status: "SUCCEEDED").select_hash(:order_id, :id)
  end

  # The platform fee for an amount, in minor units, rounded half up.
  def fee_for(amount_minor, fee_bps)
    ((amount_minor * fee_bps) + 5_000) / 10_000
  end
end
