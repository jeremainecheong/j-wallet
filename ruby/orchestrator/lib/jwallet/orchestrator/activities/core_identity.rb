# frozen_string_literal: true

require "grpc"
require "json"
require "jwallet_proto"
require "temporalio/activity"

module Jwallet
  module Orchestrator
    module Activities
      # Buyer verification activities that report to core over gRPC. Core owns
      # the identity tables and decides the buyer's tier.
      module CoreIdentity
        V1 = Jwallet::Core::V1

        # Business errors will not fix themselves, so they fail without retries.
        NON_RETRYABLE = [GRPC::InvalidArgument, GRPC::NotFound, GRPC::FailedPrecondition].freeze

        class << self
          attr_writer :stub

          def stub
            @stub ||= Jwallet::CoreStub.build(V1::IdentityService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                              caller: "orchestrator")
          end

          def call(method, request)
            stub.public_send(method, request)
          rescue *NON_RETRYABLE => e
            raise Temporalio::Error::ApplicationError.new(e.details, type: "Core#{e.class.name.split('::').last}",
                                                                     non_retryable: true)
          end

          def request_hash(request) = request.to_h.transform_keys(&:to_s)

          # The buyer's tier and where their latest check stands.
          def identity_hash(identity)
            check = identity.verification
            { "buyer_id" => identity.buyer_id, "tier" => identity.tier,
              "check_id" => check&.check_id, "check_status" => check&.status,
              "last_error_code" => check&.last_error_code.to_s }
          end
        end

        # Input: check_id. Returns check_id, buyer_id, idempotency_key, status
        # and session_id ("" until the Stripe session exists).
        class CoreGetVerificationRequest < Temporalio::Activity::Definition
          def execute(check_id)
            CoreIdentity.request_hash(CoreIdentity.call(:get_verification_request,
                                                        V1::GetVerificationRequestRequest.new(check_id:)))
          end
        end

        # Input: {check_id, session_id}.
        class CoreRecordVerificationSession < Temporalio::Activity::Definition
          def execute(input)
            request = V1::RecordVerificationSessionRequest.new(check_id: input.fetch("check_id"),
                                                               session_id: input.fetch("session_id"))
            CoreIdentity.request_hash(CoreIdentity.call(:record_verification_session, request))
          end
        end

        # Input: {snapshot, observed_at} as returned by StripeRetrieveVerificationSession.
        class CoreApplyVerificationSnapshot < Temporalio::Activity::Definition
          def execute(input)
            request = V1::ApplyVerificationSnapshotRequest.new(snapshot_json: JSON.generate(input.fetch("snapshot")),
                                                               observed_at: input.fetch("observed_at"))
            CoreIdentity.identity_hash(CoreIdentity.call(:apply_verification_snapshot, request))
          end
        end

        ALL = [CoreGetVerificationRequest, CoreRecordVerificationSession, CoreApplyVerificationSnapshot].freeze
      end
    end
  end
end
