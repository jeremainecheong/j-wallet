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
          proto = order_proto(order, payment_ids: payment_ids([order]))
          proto.reward = reward_paid(order)
          proto.merchant_name = Merchants.find!(@db, order["merchant_id"])[:name].to_s
          V1::GetOrderResponse.new(order: proto)
        end
      end

      def list_orders(request, _call)
        handle do
          rows, has_more = Orders.list(@db, merchant_id: request.merchant_id, limit: request.limit,
                                            starting_after: request.starting_after)
          orders = rows.map { |row| Orders.to_h(row) }
          payments = payment_ids(orders)
          V1::ListOrdersResponse.new(orders: orders.map { |order| order_proto(order, payment_ids: payments) }, has_more:)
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
          result = Payments.pay_with_wallet(@db, **idempotency(request), order_id: request.order_id, wallet_id: request.wallet_id,
                                                                         reward: request.reward_minor)
          order = Orders.to_h(Orders.find!(@db, result.fetch("order_id")))
          V1::PayWithWalletResponse.new(payment_id: result.fetch("payment_id"), journal_id: result.fetch("journal_id"),
                                        fee: V1::Money.new(amount_minor: result.fetch("fee_minor"), currency: order["currency"]),
                                        reward: reward_outcome(result["reward"]),
                                        order: order_proto(order, payment_ids: { order["id"] => result.fetch("payment_id") }))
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

      def reward_outcome(reward)
        reward && V1::RewardOutcome.new(used_minor: reward["used"], earned_minor: reward["earned"], stamps: reward["stamps"],
                                        stamps_earned: reward["stamps_earned"], credit_minor: reward["credit"])
      end

      # What a reward covered of a paid order.
      def reward_paid(order)
        return unless order["status"] == "COMPLETED"

        amount_minor = Payments.succeeded_for_order(@db, order["id"]).sum { it[:reward_amount] }
        V1::Money.new(amount_minor:, currency: order["currency"]) if amount_minor.positive?
      end

      # Captured payment ids of the COMPLETED orders among them.
      def payment_ids(orders)
        Payments.succeeded_by_order(@db, orders.select { it["status"] == "COMPLETED" }.map { it["id"] })
      end

      def order_proto(order, payment_ids: {})
        V1::Order.new(id: order["id"], merchant_id: order["merchant_id"], intent: :"ORDER_INTENT_#{order['intent']}",
                      amount: V1::Money.new(amount_minor: order["amount_minor"], currency: order["currency"]),
                      status: :"ORDER_STATUS_#{order['status']}", merchant_reference: order["merchant_reference"],
                      created_at: timestamp(order["created_at"]), payment_id: payment_ids[order["id"]].to_s,
                      return_url: order["return_url"].to_s)
      end
    end
  end
end
