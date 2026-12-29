# frozen_string_literal: true

require_relative "grpc_support"
require_relative "attempt_proto"

module Jwallet
  module Core
    # gRPC transport for card payments. PaymentWorkflow's core activities and
    # edge_api call it; see Payments::CardPayments for the rules.
    class CardPaymentsService < Jwallet::Core::V1::CardPaymentsService::Service
      include GrpcSupport
      include AttemptProto

      CARD = Payments::CardPayments

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def start_card_payment(request, _call)
        respond(V1::StartCardPaymentResponse) do
          CARD.start(@db, **idempotency(request), order_id: request.order_id,
                                                  payment_method_id: request.stripe_payment_method_id,
                                                  customer_id: presence(request.stripe_customer_id),
                                                  buyer_id: presence(request.buyer_id),
                                                  receipt_email: presence(request.receipt_email),
                                                  expected: request.expected_minor.nonzero?, reward: request.reward_minor)
        end
      end

      def apply_payment_intent(request, _call)
        respond(V1::ApplyPaymentIntentResponse) do
          CARD.apply_payment_intent(@db, attempt_id: request.attempt_id, payment_intent: request.payment_intent_json,
                                         source: request.source)
        end
      end

      def mark_outcome_unknown(request, _call)
        respond(V1::MarkOutcomeUnknownResponse) { CARD.mark_unknown(@db, attempt_id: request.attempt_id, reason: request.reason) }
      end

      def fail_card_payment(request, _call)
        respond(V1::FailCardPaymentResponse) { CARD.fail(@db, attempt_id: request.attempt_id, code: request.code, message: request.message) }
      end

      def request_capture(request, _call)
        respond(V1::RequestCaptureResponse) { CARD.request_capture(@db, **idempotency(request), order_id: request.order_id) }
      end

      def void_card_authorization(request, _call)
        respond(V1::VoidCardAuthorizationResponse) { CARD.request_void(@db, **idempotency(request), order_id: request.order_id) }
      end

      def apply_stripe_event(request, _call)
        respond(V1::ApplyStripeEventResponse) { CARD.apply_stripe_event(@db, stripe_event_id: request.stripe_event_id) }
      end

      def get_card_payment(request, _call)
        respond(V1::GetCardPaymentResponse) do
          next CARD.find(@db, request.attempt_id) unless request.attempt_id.empty?

          CARD.latest_for_order(@db, request.order_id) or raise CARD::NotFound, "order #{request.order_id} has no card payment"
        end
      end

      private

      # Wraps the attempt in the RPC's own response message.
      def respond(response)
        handle do
          attempt = yield
          response.new(attempt: attempt && attempt_proto(attempt))
        rescue CARD::NotFound => e
          raise GRPC::NotFound, e.message
        rescue CARD::InvalidState => e
          raise GRPC::FailedPrecondition, e.message
        rescue CARD::Mismatch, JSON::ParserError => e
          raise GRPC::InvalidArgument, e.message
        end
      end

      def presence(value) = value.to_s.empty? ? nil : value
    end
  end
end
