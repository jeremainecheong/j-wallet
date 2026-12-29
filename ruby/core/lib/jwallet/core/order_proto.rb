# frozen_string_literal: true

require "time"
require_relative "grpc_support"

module Jwallet
  module Core
    # Orders as protobuf messages, for the services that answer with one.
    module OrderProto
      V1 = Jwallet::Core::V1

      private

      # Orders.to_h carries created_at as an ISO 8601 string, so a replayed
      # idempotent response (stored as JSON) has the same shape as a fresh one.
      def timestamp(iso8601)
        return nil if iso8601.nil?

        time = Time.iso8601(iso8601)
        Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
      end

      def order_proto(order, money: {})
        payment_id, refunded_minor = money[order["id"]]&.values_at(:payment_id, :refunded_minor)
        V1::Order.new(id: order["id"], merchant_id: order["merchant_id"], intent: :"ORDER_INTENT_#{order['intent']}",
                      amount: V1::Money.new(amount_minor: order["amount_minor"], currency: order["currency"]),
                      status: :"ORDER_STATUS_#{order['status']}", merchant_reference: order["merchant_reference"],
                      created_at: timestamp(order["created_at"]), payment_id: payment_id.to_s,
                      return_url: order["return_url"].to_s, payment_link_id: order["payment_link_id"].to_s,
                      refunded_minor: refunded_minor.to_i, location_id: order["location_id"].to_s,
                      discount_code: order["discount_code"].to_s, discount_minor: order["discount_minor"].to_i,
                      invoice_id: order["invoice_id"].to_s,
                      prepaid_minor: order["prepaid_minor"].to_i, prepaid_kind: order["prepaid_kind"].to_s)
      end
    end
  end
end
