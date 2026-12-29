# frozen_string_literal: true

require "temporalio/error"
require_relative "core_client"

module Jwallet
  module Orchestrator
    # Talks to core's RefundsService over gRPC. Core is the single writer of
    # refund state and money; the refund workflow only reports Stripe's
    # answers. Every method is idempotent in core and returns the refund as
    # {"refund_id", "status" (PENDING, SUCCEEDED, FAILED), "stripe_refund_id"}.
    class RefundsClient
      # Same meaning as in CoreClient: these will never succeed on retry.
      FINAL_CODES = CoreClient::FINAL_CODES

      def self.to_h(refund)
        { "refund_id" => refund.id, "status" => refund.status.to_s.delete_prefix("REFUND_STATUS_"),
          "stripe_refund_id" => refund.stripe_refund_id.to_s.empty? ? nil : refund.stripe_refund_id }
      end

      def initialize(stub: nil, address: ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"))
        @stub = stub
        @address = address
      end

      def attach_stripe_refund(refund_id:, stripe_refund_id:)
        call(:attach_stripe_refund, :AttachStripeRefundRequest, refund_id:, stripe_refund_id:)
      end

      def complete_card_refund(refund_id:, stripe_refund_id:)
        call(:complete_card_refund, :CompleteCardRefundRequest, refund_id:, stripe_refund_id:)
      end

      def fail_card_refund(refund_id:, failure_reason:)
        call(:fail_card_refund, :FailCardRefundRequest, refund_id:, failure_reason:)
      end

      private

      def call(rpc, request_class, **fields)
        response = stub.public_send(rpc, Jwallet::Core::V1.const_get(request_class).new(**fields))
        self.class.to_h(response.refund)
      rescue StandardError => e
        type = e.respond_to?(:code) && FINAL_CODES[e.code]
        raise unless type

        raise Temporalio::Error::ApplicationError.new(e.message, type:, non_retryable: true)
      end

      # Loaded lazily: the generated RefundsService code comes with core's
      # refunds change, and specs inject a fake instead.
      def stub
        @stub ||= begin
          require "jwallet/core_stub"
          require "jwallet/core/v1/refunds_services_pb"
          Jwallet::CoreStub.build(Jwallet::Core::V1::RefundsService, @address, caller: "orchestrator")
        end
      end
    end
  end
end
