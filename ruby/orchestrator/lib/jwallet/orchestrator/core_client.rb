# frozen_string_literal: true

require "json"
require "temporalio/error"

module Jwallet
  module Orchestrator
    # Talks to core's CardPaymentsService over gRPC. Core is the single writer
    # of payment state; the workflow only reports Stripe's answers to it and
    # branches on the attempt status core returns.
    #
    # Every method returns the attempt as a Hash, or nil when core says the
    # input concerned no card attempt:
    #   {"attempt_id", "status" (e.g. "CAPTURED"), "payment_intent_id", "created_at"}
    class CoreClient
      # gRPC codes that mean "this request will never succeed": retrying them
      # would only hide a bug, so the activity fails without retry.
      FINAL_CODES = { 3 => "CoreInvalidArgument", 5 => "CoreNotFound", 9 => "CoreFailedPrecondition" }.freeze

      # CardPaymentAttempt message (or anything shaped like it) to a Hash.
      def self.to_h(attempt)
        return nil if attempt.nil?

        { "attempt_id" => attempt.attempt_id, "status" => attempt.status.to_s.delete_prefix("CARD_PAYMENT_STATUS_"),
          "payment_intent_id" => attempt.payment_intent_id.to_s.empty? ? nil : attempt.payment_intent_id,
          "created_at" => attempt.created_at.to_s.empty? ? nil : attempt.created_at }
      end

      def initialize(stub: nil, address: ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"))
        @stub = stub
        @address = address
      end

      def apply_payment_intent(attempt_id:, payment_intent:, source:)
        call(:apply_payment_intent, :ApplyPaymentIntentRequest,
             attempt_id:, payment_intent_json: JSON.generate(payment_intent), source:)
      end

      def mark_outcome_unknown(attempt_id:, reason:)
        call(:mark_outcome_unknown, :MarkOutcomeUnknownRequest, attempt_id:, reason:)
      end

      def fail_card_payment(attempt_id:, code:, message:)
        call(:fail_card_payment, :FailCardPaymentRequest, attempt_id:, code:, message:)
      end

      def get_card_payment(attempt_id:)
        call(:get_card_payment, :GetCardPaymentRequest, attempt_id:)
      end

      def apply_stripe_event(stripe_event_id:)
        call(:apply_stripe_event, :ApplyStripeEventRequest, stripe_event_id:)
      end

      private

      def call(rpc, request_class, **fields)
        response = stub.public_send(rpc, Jwallet::Core::V1.const_get(request_class).new(**fields))
        self.class.to_h(response.attempt)
      rescue StandardError => e
        type = e.respond_to?(:code) && FINAL_CODES[e.code]
        raise unless type

        raise Temporalio::Error::ApplicationError.new(e.message, type:, non_retryable: true)
      end

      # Loaded lazily: the generated CardPaymentsService code comes with core's
      # card payments change, and specs inject a fake instead.
      def stub
        @stub ||= begin
          require "jwallet/core_stub"
          require "jwallet/core/v1/card_payments_services_pb"
          Jwallet::CoreStub.build(Jwallet::Core::V1::CardPaymentsService, @address, caller: "orchestrator")
        end
      end
    end
  end
end
