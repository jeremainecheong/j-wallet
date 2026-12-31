# frozen_string_literal: true

require "securerandom"

module Payments
  # The part of an order that prepaid money covers, as a payment of its own
  # beside the card's or balance's. Orders calls it in the transaction that
  # starts, ends or falls through with the order's payment.
  module PrepaidPart
    module_function

    def claimed(db, order) = Prepaid.hold!(db, order)
    def given_back(db, order) = Prepaid.release!(db, order)
    def repriced(db, order) = Prepaid.replan!(db, order)

    def paid(db, order, payment_id)
      Prepaid.activate!(db, order) if order[:prepaid_kind]
      return unless order[:prepaid_amount].positive?

      buyer_id = Prepaid.spend!(db, order)
      record(db, order, Orders.due(order).zero? ? payment_id : Jwallet::Shared::Ids.fresh, buyer_id)
    end

    # No fee: the shop paid that when it sold the credit.
    def record(db, order, payment_id, buyer_id)
      amount, currency, merchant_id = order.values_at(:prepaid_amount, :currency, :merchant_id)
      payload = { payment_id:, order_id: order[:id], merchant_id:, method: "PREPAID", amount_minor: amount, fee_minor: 0,
                  currency: }
      Ledger.post(db, kind: "prepaid_spent", reference_type: "payments.payment", reference_id: payment_id, currency:,
                      entries: [[Prepaid.account(db, merchant_id, currency), -amount],
                                [Funds.merchant_pending_account(db, merchant_id, currency), amount]]) do |journal_id|
        [db[TABLE].insert_sql(id: payment_id, order_id: order[:id], method: "PREPAID", amount:, fee: 0, currency:,
                              status: "SUCCEEDED", journal_id:, buyer_id:),
         Jwallet::Shared::Outbox.insert_sql(db, topic: EVENTS_TOPIC, partition_key: order[:id],
                                                event_type: "payment.succeeded", payload:)]
      end
    end
    private_class_method :record
  end
end
