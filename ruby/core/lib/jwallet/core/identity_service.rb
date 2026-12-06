# frozen_string_literal: true

require "json"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for buyer KYC (the Identity module).
    class IdentityService < Jwallet::Core::V1::IdentityService::Service
      include GrpcSupport

      def initialize(db: Core.db, allow_test_verification: ENV["JWALLET_ALLOW_TEST_VERIFICATION"] == "1")
        super()
        @db = db
        @allow_test_verification = allow_test_verification
      end

      def get_buyer_identity(request, _call)
        handle { identity(Identity.status(@db, request.buyer_id)) }
      end

      def submit_buyer_profile(request, _call)
        handle do
          profile = { buyer_id: request.buyer_id, first_name: request.first_name, last_name: request.last_name,
                      country: request.country }
          identity(Identity.submit_profile(@db, **idempotency(request), **profile))
        end
      end

      def start_verification(request, _call)
        handle { verification(Identity.start_verification(@db, **idempotency(request), buyer_id: request.buyer_id)) }
      end

      def get_verification_request(request, _call)
        handle { verification(Identity.verification_request(@db, request.check_id)) }
      end

      def record_verification_session(request, _call)
        handle do
          verification(Identity.record_verification_session(@db, check_id: request.check_id,
                                                                 session_id: request.session_id))
        end
      end

      def apply_verification_snapshot(request, _call)
        handle do
          snapshot = JSON.parse(request.snapshot_json)
          identity(Identity.apply_verification(@db, snapshot:, observed_at: request.observed_at))
        rescue JSON::ParserError
          raise ArgumentError, "snapshot_json is not valid JSON"
        end
      end

      def find_buyer_by_session(request, _call)
        handle { V1::FindBuyerBySessionResponse.new(buyer_id: Identity.buyer_id_for_session(@db, request.session_id).to_s) }
      end

      def restrict_buyer(request, _call)
        handle do
          restriction(Identity.restrict(@db, **idempotency(request), buyer_id: request.buyer_id, product: request.product,
                                                                     reason: request.reason))
        end
      end

      def lift_buyer_restriction(request, _call)
        handle do
          restriction(Identity.lift_restriction(@db, actor: idempotency(request).fetch(:actor),
                                                     restriction_id: request.restriction_id))
        end
      end

      def verify_buyer_for_test(request, _call)
        raise GRPC::PermissionDenied, "test verification is disabled on this server" unless @allow_test_verification

        handle { identity(Identity.verify_for_test(@db, **idempotency(request), buyer_id: request.buyer_id)) }
      end

      private

      # Identity errors first, then the shared mapping in GrpcSupport.
      def handle(&)
        super
      rescue Identity::NotFound => e
        fail_with GRPC::NotFound, e.message, "resource_missing"
      rescue Identity::InvalidRequest => e
        fail_with GRPC::InvalidArgument, e.message, "parameter_invalid"
      rescue Identity::Conflict => e
        fail_with GRPC::FailedPrecondition, e.message, "identity_state_invalid"
      end

      def identity(status)
        V1::BuyerIdentity.new(
          buyer_id: status["buyer_id"], tier: status["tier"], next_action: status["next_action"],
          limits: limits(status["limits"]),
          profile: status["profile"] && V1::BuyerProfile.new(**status["profile"].transform_keys(&:to_sym)),
          verification: status["verification"] && V1::VerificationCheck.new(
            **status["verification"].transform_keys(&:to_sym), last_error_code: status["verification"]["last_error_code"].to_s,
                                                               created_at: status["verification"]["created_at"].to_s
          ),
          restrictions: status["restrictions"].map { |r| restriction(r) }
        )
      end

      def limits(view)
        V1::WalletLimits.new(**view.compact.transform_keys(&:to_sym))
      end

      def verification(request)
        V1::VerificationRequest.new(**request.transform_keys(&:to_sym), session_id: request["session_id"].to_s)
      end

      def restriction(view) = V1::BuyerRestriction.new(**view.transform_keys(&:to_sym))
    end
  end
end
