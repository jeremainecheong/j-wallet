# frozen_string_literal: true

require "json"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for merchant onboarding (the Onboarding module).
    class OnboardingService < Jwallet::Core::V1::OnboardingService::Service
      include GrpcSupport

      def initialize(db: Core.db, allow_test_onboarding: ENV["JWALLET_ALLOW_TEST_ONBOARDING"] == "1")
        super()
        @db = db
        @allow_test_onboarding = allow_test_onboarding
      end

      def submit_application(request, _call)
        handle do
          result = Onboarding.submit_application(@db, **idempotency(request), application: application(request))
          V1::SubmitApplicationResponse.new(merchant_id: result.fetch("merchant_id"), status: result.fetch("status"))
        end
      end

      def get_onboarding(request, _call)
        handle { V1::GetOnboardingResponse.new(onboarding: onboarding(Onboarding.status(@db, request.merchant_id))) }
      end

      def get_connected_account_request(request, _call)
        handle do
          result = Onboarding.connected_account_request(@db, request.merchant_id)
          V1::GetConnectedAccountRequestResponse.new(**result.transform_keys(&:to_sym),
stripe_account_id: result["stripe_account_id"].to_s)
        end
      end

      def record_connected_account(request, _call)
        handle do
          status = Onboarding.record_connected_account(@db, merchant_id: request.merchant_id,
                                                            stripe_account_id: request.stripe_account_id)
          V1::RecordConnectedAccountResponse.new(onboarding: onboarding(status))
        end
      end

      def apply_account_snapshot(request, _call)
        handle do
          snapshot = JSON.parse(request.snapshot_json)
          status = Onboarding.apply_account(@db, snapshot:, observed_at: request.observed_at)
          V1::ApplyAccountSnapshotResponse.new(onboarding: onboarding(status))
        rescue JSON::ParserError
          raise ArgumentError, "snapshot_json is not valid JSON"
        end
      end

      def find_merchant_by_account(request, _call)
        handle do
          V1::FindMerchantByAccountResponse.new(merchant_id: Onboarding.merchant_id_for_account(@db,
                                                                                                request.stripe_account_id).to_s)
        end
      end

      def restrict_product(request, _call)
        handle do
          restriction = Onboarding.restrict(@db, **idempotency(request), merchant_id: request.merchant_id,
                                                                         product: request.product, reason: request.reason)
          V1::RestrictProductResponse.new(restriction: V1::Restriction.new(**restriction.transform_keys(&:to_sym)))
        end
      end

      def lift_restriction(request, _call)
        handle do
          restriction = Onboarding.lift_restriction(@db, actor: idempotency(request).fetch(:actor),
                                                         restriction_id: request.restriction_id)
          V1::LiftRestrictionResponse.new(restriction: V1::Restriction.new(**restriction.transform_keys(&:to_sym)))
        end
      end

      def verify_for_test(request, _call)
        raise GRPC::PermissionDenied, "test onboarding is disabled on this server" unless @allow_test_onboarding

        handle do
          status = Onboarding.verify_for_test(@db, **idempotency(request), merchant_id: request.merchant_id)
          V1::VerifyForTestResponse.new(onboarding: onboarding(status))
        end
      end

      private

      # Onboarding errors first, then the shared mapping in GrpcSupport.
      def handle(&)
        super
      rescue Onboarding::NotSubmitted => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue Onboarding::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue Onboarding::AlreadySubmitted, Onboarding::Conflict => e
        fail_with GRPC::FailedPrecondition, e.message, "onboarding_state_invalid"
      end

      def application(request)
        {
          merchant_id: request.merchant_id, business_type: request.business_type, legal_name: request.legal_name,
          country: request.country, support_email: request.support_email,
          representative: request.representative && person(request.representative),
          people: request.people.map { |p| person(p).merge(relationship: p.relationship) },
          capabilities: request.capabilities.to_a
        }
      end

      def person(proto) = { first_name: proto.first_name, last_name: proto.last_name, email: proto.email }

      def onboarding(status)
        V1::Onboarding.new(
          **status.slice("merchant_id", "livemode", "submitted", "verification_status", "charges_enabled", "payouts_enabled",
                         "next_actions").transform_keys(&:to_sym),
          stripe_account_id: status["stripe_account_id"].to_s,
          capabilities: status["capabilities"],
          current_deadline: status["current_deadline"].to_i,
          eligibility: status["eligibility"].map do |product, decision|
            V1::ProductEligibility.new(product:, eligible: decision["eligible"], reasons: decision["reasons"])
          end,
          restrictions: status["restrictions"].map { |r| V1::Restriction.new(**r.transform_keys(&:to_sym)) }
        )
      end
    end
  end
end
