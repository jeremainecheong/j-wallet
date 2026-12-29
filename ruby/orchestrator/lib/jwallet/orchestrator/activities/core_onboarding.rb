# frozen_string_literal: true

require "grpc"
require "json"
require "jwallet_proto"
require "temporalio/activity"

module Jwallet
  module Orchestrator
    module Activities
      # Onboarding activities that report to core over gRPC. Core owns the
      # onboarding tables; workflows never touch the database.
      module CoreOnboarding
        V1 = Jwallet::Core::V1

        # Business errors (bad input, missing application) will not fix
        # themselves, so they fail the activity without retries.
        NON_RETRYABLE = [GRPC::InvalidArgument, GRPC::NotFound, GRPC::FailedPrecondition].freeze

        class << self
          attr_writer :stub

          def stub
            @stub ||= Jwallet::CoreStub.build(V1::OnboardingService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                              caller: "orchestrator")
          end

          def call(method, request)
            stub.public_send(method, request)
          rescue *NON_RETRYABLE => e
            raise Temporalio::Error::ApplicationError.new(e.details, type: "Core#{e.class.name.split('::').last}",
                                                                     non_retryable: true)
          end

          def onboarding_hash(onboarding)
            {
              "merchant_id" => onboarding.merchant_id, "stripe_account_id" => onboarding.stripe_account_id,
              "verification_status" => onboarding.verification_status, "next_actions" => onboarding.next_actions.to_a,
              "eligibility" => onboarding.eligibility.to_h { |e| [e.product, e.eligible] }
            }
          end
        end

        # Input: merchant_id. Returns what to send Stripe, with a durable
        # idempotency key, and stripe_account_id ("" until created).
        class CoreGetConnectedAccountRequest < Temporalio::Activity::Definition
          def execute(merchant_id)
            response = CoreOnboarding.call(:get_connected_account_request, V1::GetConnectedAccountRequestRequest.new(merchant_id:))
            response.to_h.transform_keys(&:to_s).merge("requested_capabilities" => response.requested_capabilities.to_a)
          end
        end

        # Input: {merchant_id, stripe_account_id}.
        class CoreRecordConnectedAccount < Temporalio::Activity::Definition
          def execute(input)
            request = V1::RecordConnectedAccountRequest.new(merchant_id: input.fetch("merchant_id"),
                                                            stripe_account_id: input.fetch("stripe_account_id"))
            CoreOnboarding.onboarding_hash(CoreOnboarding.call(:record_connected_account, request).onboarding)
          end
        end

        # Input: {snapshot, observed_at} as returned by StripeRetrieveAccount.
        class CoreApplyAccountSnapshot < Temporalio::Activity::Definition
          def execute(input)
            request = V1::ApplyAccountSnapshotRequest.new(snapshot_json: JSON.generate(input.fetch("snapshot")),
                                                          observed_at: input.fetch("observed_at"))
            CoreOnboarding.onboarding_hash(CoreOnboarding.call(:apply_account_snapshot, request).onboarding)
          end
        end

        # Input: Stripe account id. Returns the merchant id or nil.
        class CoreFindMerchantByAccount < Temporalio::Activity::Definition
          def execute(stripe_account_id)
            merchant_id = CoreOnboarding.call(:find_merchant_by_account,
                                              V1::FindMerchantByAccountRequest.new(stripe_account_id:)).merchant_id
            merchant_id.empty? ? nil : merchant_id
          end
        end

        ALL = [CoreGetConnectedAccountRequest, CoreRecordConnectedAccount, CoreApplyAccountSnapshot,
               CoreFindMerchantByAccount].freeze
      end
    end
  end
end
