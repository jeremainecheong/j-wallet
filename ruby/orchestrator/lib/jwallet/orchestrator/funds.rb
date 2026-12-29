# frozen_string_literal: true

require "grpc"
require "jwallet_proto"
require "temporalio/activity"
require "temporalio/error"
require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../orchestrator"

module Jwallet
  module Orchestrator
    # Merchant fund releases: a scheduled workflow (bin/schedules) that asks
    # core to move settled pending funds to available and to release reserves
    # and holds that are due. Core does the money work; this only times it.
    module Funds
      # The gRPC stub for core's FundsService. Specs replace it.
      module CoreStub
        class << self
          def funds
            @funds ||= Jwallet::CoreStub.build(Jwallet::Core::V1::FundsService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                               caller: "orchestrator")
          end

          attr_writer :funds
        end
      end

      # {currency, settle_delay_seconds, after} -> {merchants_released, released_minor, reserved_minor, holds_released},
      # with "after" when there are more shops than fit in one call: ask again with it.
      # Core's refusals are non-retryable; anything else (core down) is retried.
      class RunReleases < Temporalio::Activity::Definition
        activity_name "CoreRunFundReleases"
        REJECTIONS = [GRPC::InvalidArgument, GRPC::NotFound, GRPC::FailedPrecondition].freeze

        # Core ends connections that are a minute old.
        MAX_SECONDS = 30

        def execute(input)
          request = Jwallet::Core::V1::RunReleasesRequest.new(currency: input.fetch("currency"),
                                                              settle_delay_seconds: input.fetch("settle_delay_seconds"),
                                                              after_merchant_id: input["after"].to_s, max_seconds: MAX_SECONDS)
          response = CoreStub.funds.run_releases(request)
          totals = { "merchants_released" => response.merchants_released, "holds_released" => response.holds_released,
                     "released_minor" => response.released&.amount_minor.to_i,
                     "reserved_minor" => response.reserved&.amount_minor.to_i }
          response.more ? totals.merge("after" => response.last_merchant_id) : totals
        rescue *REJECTIONS => e
          raise Temporalio::Error::ApplicationError.new(e.details, type: "CoreRejected", non_retryable: true)
        end
      end

      # One release pass. Every step in core is idempotent, so a retried or
      # overlapping run releases nothing twice.
      class ReleaseWorkflow < Temporalio::Workflow::Definition
        workflow_name "FundReleases"

        def execute(input = {})
          request = { "currency" => input.fetch("currency", "USD"),
                      "settle_delay_seconds" => input.fetch("settle_delay_seconds", 0) }
          totals = release(request)
          while (after = totals.delete("after"))
            totals.merge!(release(request.merge("after" => after))) { |_, so_far, more| so_far + more }
          end
          totals
        end

        private

        def release(request)
          Temporalio::Workflow.execute_activity(RunReleases, request, start_to_close_timeout: 300,
                                                                      retry_policy: Temporalio::RetryPolicy.new(max_attempts: 5))
        end
      end

      WORKFLOWS = [ReleaseWorkflow].freeze
      ACTIVITIES = [RunReleases].freeze
    end
  end
end
