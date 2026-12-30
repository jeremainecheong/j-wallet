# frozen_string_literal: true

require_relative "grpc_support"
require_relative "order_proto"
require_relative "tax_proto"

module Jwallet
  module Core
    # gRPC transport for the orders and payments packs.
    class OrdersService < Jwallet::Core::V1::OrdersService::Service
      include GrpcSupport
      include OrderProto
      include TaxProto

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
          order = Placement.write(@db, merchant_id: request.merchant_id) do |cluster|
            Orders.create(cluster.db, **idempotency(request), **attributes)
          end
          V1::CreateOrderResponse.new(order: order_proto(order))
        end
      end

      def get_order(request, _call)
        handle do
          Placement.read(@db, order_id: request.id) do |cluster|
            order = Orders.to_h(Orders.find!(cluster.db, request.id))
            proto = order_proto(order, money: money_by_order([order], cluster.db))
            proto.reward = reward_paid(order, cluster.db)
            V1::GetOrderResponse.new(order: itemize(proto, cluster.db))
          end
        end
      end

      def list_orders(request, _call)
        handle do
          Placement.read(@db, merchant_id: request.merchant_id) do |cluster|
            rows, has_more = Orders.list(cluster.db, merchant_id: request.merchant_id, limit: request.limit,
                                                     starting_after: request.starting_after,
                                                     payment_link_id: request.payment_link_id)
            orders = rows.map { |row| Orders.to_h(row) }
            money = money_by_order(orders, cluster.db)
            V1::ListOrdersResponse.new(orders: orders.map { |order| order_proto(order, money:) }, has_more:)
          end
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
          row = nil
          result = Placement.pay_with_wallet(@db, **idempotency(request),
                                             order_id: request.order_id, wallet_id: request.wallet_id,
                                             reward: request.reward_minor, expected: request.expected_minor.nonzero?) { row = it }
          order = Orders.to_h(row || Placement.read(@db, order_id: result.fetch("order_id")) do |cluster|
            Orders.find!(cluster.db, result.fetch("order_id"))
          end)
          money = { order["id"] => { payment_id: result.fetch("payment_id") } }
          V1::PayWithWalletResponse.new(payment_id: result.fetch("payment_id"), journal_id: result.fetch("journal_id"),
                                        fee: V1::Money.new(amount_minor: result.fetch("fee_minor"), currency: order["currency"]),
                                        reward: reward_outcome(result["reward"]),
                                        order: order_proto(order, money:))
        end
      end

      private

      def reward_outcome(reward)
        reward && V1::RewardOutcome.new(used_minor: reward["used"], earned_minor: reward["earned"], stamps: reward["stamps"],
                                        stamps_earned: reward["stamps_earned"], credit_minor: reward["credit"])
      end

      # What a reward covered of a paid order.
      def reward_paid(order, db)
        return unless order["status"] == "COMPLETED"

        amount_minor = Payments.succeeded_for_order(db, order["id"]).sum { it[:reward_amount] }
        V1::Money.new(amount_minor:, currency: order["currency"]) if amount_minor.positive?
      end

      # The captured payment and refunded amount of the COMPLETED orders among them.
      def money_by_order(orders, db)
        Payments.taken_and_refunded(db, orders.select { it["status"] == "COMPLETED" }.map { it["id"] })
      end
    end
  end
end
