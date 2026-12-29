# frozen_string_literal: true

require "time"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the orders and payments packs.
    class OrdersService < Jwallet::Core::V1::OrdersService::Service
      include GrpcSupport

      INTENTS = { ORDER_INTENT_CAPTURE: "CAPTURE", ORDER_INTENT_AUTHORIZE: "AUTHORIZE" }.freeze

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def create_order(request, _call)
        handle do
          intent = INTENTS.fetch(request.intent) { raise ArgumentError, "intent is required" }
          attributes = { intent:, merchant_id: request.merchant_id, amount: money(request.amount),
                         merchant_reference: request.merchant_reference, return_url: request.return_url }
          order = Orders.create(@db, **idempotency(request), **attributes)
          V1::CreateOrderResponse.new(order: order_proto(order))
        end
      end

      def get_order(request, _call)
        handle do
          order = Orders.to_h(Orders.find!(@db, request.id))
          proto = order_proto(order, money: money_by_order([order]))
          proto.merchant_name = Merchants.find!(@db, order["merchant_id"])[:name].to_s
          V1::GetOrderResponse.new(order: proto)
        end
      end

      def list_orders(request, _call)
        handle do
          rows, has_more = Orders.list(@db, merchant_id: request.merchant_id, limit: request.limit,
                                            starting_after: request.starting_after)
          orders = rows.map { |row| Orders.to_h(row) }
          money = money_by_order(orders)
          V1::ListOrdersResponse.new(orders: orders.map { |order| order_proto(order, money:) }, has_more:)
        end
      end

      # Captures an AUTHORIZE order's card authorization. The caller signals
      # the attempt's PaymentWorkflow ("capture"); status is CAPTURE_REQUESTED
      # until Stripe answers.
      def capture_order(request, _call)
        handle do
          attempt = Payments::CardPayments.request_capture(@db, **idempotency(request), order_id: request.order_id)
          V1::CaptureOrderResponse.new(payment_attempt_id: attempt.fetch("attempt_id"), status: attempt.fetch("status"))
        rescue Payments::CardPayments::InvalidState => e
          raise GRPC::FailedPrecondition, e.message
        end
      end

      def pay_with_wallet(request, _call)
        handle do
          result = Payments.pay_with_wallet(@db, **idempotency(request), order_id: request.order_id, wallet_id: request.wallet_id)
          order = Orders.to_h(Orders.find!(@db, result.fetch("order_id")))
          money = { order["id"] => { payment_id: result.fetch("payment_id") } }
          V1::PayWithWalletResponse.new(payment_id: result.fetch("payment_id"), journal_id: result.fetch("journal_id"),
                                        fee: V1::Money.new(amount_minor: result.fetch("fee_minor"), currency: order["currency"]),
                                        order: order_proto(order, money:))
        end
      end

      private

      # Orders.to_h carries created_at as an ISO 8601 string, so a replayed
      # idempotent response (stored as JSON) has the same shape as a fresh one.
      def timestamp(iso8601)
        return nil if iso8601.nil?

        time = Time.iso8601(iso8601)
        Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
      end

      # The captured payment and refunded amount of the COMPLETED orders among them.
      def money_by_order(orders)
        Payments.taken_and_refunded(@db, orders.select { it["status"] == "COMPLETED" }.map { it["id"] })
      end

      def order_proto(order, money: {})
        payment_id, refunded_minor = money[order["id"]]&.values_at(:payment_id, :refunded_minor)
        V1::Order.new(id: order["id"], merchant_id: order["merchant_id"], intent: :"ORDER_INTENT_#{order['intent']}",
                      amount: V1::Money.new(amount_minor: order["amount_minor"], currency: order["currency"]),
                      status: :"ORDER_STATUS_#{order['status']}", merchant_reference: order["merchant_reference"],
                      created_at: timestamp(order["created_at"]), payment_id: payment_id.to_s,
                      return_url: order["return_url"].to_s, refunded_minor: refunded_minor.to_i)
      end
    end
  end
end
