# frozen_string_literal: true

require "json"
require "temporalio/error"

module Jwallet
  module Orchestrator
    # Talks to core's DisputesService over gRPC. Core keeps the case and its
    # money; DisputeWorkflow calls Stripe and reports Stripe's answers here.
    #
    # Every method returns the case as a Hash with string keys: dispute_id,
    # stripe_dispute_id, merchant_id, amount_minor, currency, status,
    # disposition, evidence (Hash), evidence_submitted_at, evidence_due_by,
    # closed_at (times as RFC 3339 strings or nil).
    class DisputesClient
      # gRPC codes that will never succeed on retry.
      FINAL_CODES = { 3 => "CoreInvalidArgument", 5 => "CoreNotFound", 9 => "CoreFailedPrecondition" }.freeze

      def self.to_h(dispute)
        blank = ->(value) { value.to_s.empty? ? nil : value }
        {
          "dispute_id" => dispute.id, "stripe_dispute_id" => dispute.stripe_dispute_id,
          "merchant_id" => blank.call(dispute.merchant_id), "amount_minor" => dispute.amount&.amount_minor,
          "currency" => dispute.amount&.currency, "status" => dispute.status, "disposition" => blank.call(dispute.disposition),
          "evidence" => dispute.evidence.to_h, "evidence_submitted_at" => blank.call(dispute.evidence_submitted_at),
          "evidence_due_by" => blank.call(dispute.evidence_due_by), "closed_at" => blank.call(dispute.closed_at)
        }
      end

      def initialize(stub: nil, address: ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"))
        @stub = stub
        @address = address
      end

      def apply_stripe_dispute(dispute:, stripe_event_id: nil)
        call(:apply_stripe_dispute, :ApplyStripeDisputeRequest, dispute_json: JSON.generate(dispute),
                                                                stripe_event_id: stripe_event_id.to_s)
      end

      def get_dispute(dispute_id: nil, stripe_dispute_id: nil)
        call(:get_dispute, :GetDisputeRequest, dispute_id: dispute_id.to_s, stripe_dispute_id: stripe_dispute_id.to_s)
      end

      def record_submission(dispute_id:, actor:, dispute:)
        call(:record_dispute_submission, :RecordDisputeSubmissionRequest, dispute_id:, actor:,
                                                                          dispute_json: JSON.generate(dispute))
      end

      def record_acceptance(dispute_id:, actor:, reason:, dispute:)
        call(:record_dispute_acceptance, :RecordDisputeAcceptanceRequest, dispute_id:, actor:, reason: reason.to_s,
                                                                          dispute_json: JSON.generate(dispute))
      end

      def add_note(dispute_id:, kind:, actor:, detail: {})
        call(:add_dispute_note, :AddDisputeNoteRequest, dispute_id:, kind:, actor:, detail_json: JSON.generate(detail || {}))
      end

      private

      def call(rpc, request_class, **fields)
        response = stub.public_send(rpc, Jwallet::Core::V1.const_get(request_class).new(**fields))
        self.class.to_h(response.dispute)
      rescue StandardError => e
        type = e.respond_to?(:code) && FINAL_CODES[e.code]
        raise unless type

        raise Temporalio::Error::ApplicationError.new(e.message, type:, non_retryable: true)
      end

      def stub
        @stub ||= begin
          require "jwallet/core_stub"
          require "jwallet/core/v1/disputes_services_pb"
          Jwallet::CoreStub.build(Jwallet::Core::V1::DisputesService, @address, caller: "orchestrator")
        end
      end
    end
  end
end
