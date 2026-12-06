# frozen_string_literal: true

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
                         merchant_reference: request.merchant_reference }
          order = Orders.create(@db, **idempotency(request), **attributes)
          V1::CreateOrderResponse.new(order: order_proto(order))
        end
      end

      def get_order(request, _call)
        handle { V1::GetOrderResponse.new(order: order_proto(Orders.to_h(Orders.find!(@db, request.id)))) }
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
          V1::PayWithWalletResponse.new(payment_id: result.fetch("payment_id"), journal_id: result.fetch("journal_id"),
                                        fee: V1::Money.new(amount_minor: result.fetch("fee_minor"), currency: order["currency"]),
                                        order: order_proto(order))
        end
      end

      private

      def order_proto(order)
        V1::Order.new(id: order["id"], merchant_id: order["merchant_id"], intent: :"ORDER_INTENT_#{order['intent']}",
                      amount: V1::Money.new(amount_minor: order["amount_minor"], currency: order["currency"]),
                      status: :"ORDER_STATUS_#{order['status']}", merchant_reference: order["merchant_reference"])
      end
    end
  end
end
