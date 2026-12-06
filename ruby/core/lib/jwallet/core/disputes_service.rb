# frozen_string_literal: true

require "json"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for the cases pack's disputes. The dispute workflow is its
    # main caller: it calls Stripe, then records Stripe's answer here.
    class DisputesService < Jwallet::Core::V1::DisputesService::Service
      include GrpcSupport

      def initialize(db: Core.db)
        super()
        @db = db
      end

      def apply_stripe_dispute(request, _call)
        respond(V1::ApplyStripeDisputeResponse) do
          Disputes.apply_stripe_dispute(@db, dispute: parse(request.dispute_json),
                                             stripe_event_id: presence(request.stripe_event_id))
        end
      end

      def get_dispute(request, _call)
        respond(V1::GetDisputeResponse) do
          next Disputes.get(@db, request.dispute_id) unless request.dispute_id.empty?

          Disputes.find_by_stripe_id(@db, request.stripe_dispute_id) or
            raise Disputes::NotFound, "dispute #{request.stripe_dispute_id} not found"
        end
      end

      def list_disputes(request, _call)
        handle do
          disputes, has_more = Disputes.list(@db, merchant_id: request.merchant_id, limit: request.limit,
                                                  starting_after: request.starting_after)
          V1::ListDisputesResponse.new(disputes: disputes.map { dispute_proto(it) }, has_more:)
        rescue Disputes::NotFound, Disputes::InvalidRequest => e
          raise GRPC::InvalidArgument, e.message
        end
      end

      def save_dispute_evidence(request, _call)
        respond(V1::SaveDisputeEvidenceResponse) do
          Disputes.save_evidence(@db, **idempotency(request), dispute_id: request.dispute_id, evidence: request.evidence.to_h)
        end
      end

      def record_dispute_submission(request, _call)
        respond(V1::RecordDisputeSubmissionResponse) do
          Disputes.record_submission(@db, dispute_id: request.dispute_id, actor: actor(request),
                                          dispute: parse(request.dispute_json))
        end
      end

      def record_dispute_acceptance(request, _call)
        respond(V1::RecordDisputeAcceptanceResponse) do
          Disputes.record_acceptance(@db, dispute_id: request.dispute_id, actor: actor(request), reason: request.reason,
                                          dispute: parse(request.dispute_json))
        end
      end

      def add_dispute_note(request, _call)
        respond(V1::AddDisputeNoteResponse) do
          raise ArgumentError, "kind is required" if request.kind.empty?

          detail = request.detail_json.empty? ? {} : parse(request.detail_json)
          Disputes.note(@db, dispute_id: request.dispute_id, kind: request.kind, actor: actor(request), detail:)
        end
      end

      private

      # Disputes' errors map here so the shared GrpcSupport stays untouched.
      def respond(response_class)
        handle do
          response_class.new(dispute: dispute_proto(yield))
        rescue Disputes::NotFound => e
          raise GRPC::NotFound, e.message
        rescue Disputes::InvalidRequest => e
          raise GRPC::InvalidArgument, e.message
        rescue Disputes::InvalidState => e
          raise GRPC::FailedPrecondition, e.message
        end
      end

      def dispute_proto(dispute)
        V1::Dispute.new(
          id: dispute["dispute_id"], stripe_dispute_id: dispute["stripe_dispute_id"],
          stripe_charge_id: dispute["stripe_charge_id"], stripe_payment_intent_id: dispute["stripe_payment_intent_id"].to_s,
          payment_id: dispute["payment_id"].to_s, merchant_id: dispute["merchant_id"].to_s,
          amount: V1::Money.new(amount_minor: dispute["amount_minor"], currency: dispute["currency"]),
          reason: dispute["reason"], status: dispute["status"], disposition: dispute["disposition"].to_s,
          evidence: dispute["evidence"], evidence_submitted_at: dispute["evidence_submitted_at"].to_s,
          evidence_due_by: dispute["evidence_due_by"].to_s, opened_at: dispute["opened_at"].to_s,
          closed_at: dispute["closed_at"].to_s, movements: dispute["movements"].map { |m| movement_proto(m) }
        )
      end

      def movement_proto(movement)
        V1::DisputeMovement.new(kind: movement["kind"], journal_id: movement["journal_id"], hold_id: movement["hold_id"].to_s,
                                amount: V1::Money.new(amount_minor: movement["amount_minor"], currency: movement["currency"]))
      end

      def parse(json)
        JSON.parse(json)
      rescue JSON::ParserError
        raise ArgumentError, "expected a JSON object"
      end

      def actor(request)
        raise ArgumentError, "actor is required" if request.actor.empty?

        request.actor
      end

      def presence(value) = value.to_s.empty? ? nil : value
    end
  end
end
