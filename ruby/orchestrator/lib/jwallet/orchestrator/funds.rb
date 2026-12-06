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
            @funds ||= Jwallet::Core::V1::FundsService::Stub.new(ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                                                 :this_channel_is_insecure)
          end

          attr_writer :funds
        end
      end

      # {currency, settle_delay_seconds} -> {merchants_released, released_minor, reserved_minor, holds_released}.
      # Core's refusals are non-retryable; anything else (core down) is retried.
      class RunReleases < Temporalio::Activity::Definition
        activity_name "CoreRunFundReleases"
        REJECTIONS = [GRPC::InvalidArgument, GRPC::NotFound, GRPC::FailedPrecondition].freeze

        def execute(input)
          request = Jwallet::Core::V1::RunReleasesRequest.new(currency: input.fetch("currency"),
                                                              settle_delay_seconds: input.fetch("settle_delay_seconds"))
          response = CoreStub.funds.run_releases(request)
          { "merchants_released" => response.merchants_released, "released_minor" => response.released&.amount_minor.to_i,
            "reserved_minor" => response.reserved&.amount_minor.to_i, "holds_released" => response.holds_released }
        rescue *REJECTIONS => e
          raise Temporalio::Error::ApplicationError.new(e.details, type: "CoreRejected", non_retryable: true)
        end
      end

      # One release pass. Every step in core is idempotent, so a retried or
      # overlapping run releases nothing twice.
      class ReleaseWorkflow < Temporalio::Workflow::Definition
        workflow_name "FundReleases"

        def execute(input = {})
          Temporalio::Workflow.execute_activity(
            RunReleases,
            { "currency" => input.fetch("currency", "USD"), "settle_delay_seconds" => input.fetch("settle_delay_seconds", 0) },
            start_to_close_timeout: 300,
            retry_policy: Temporalio::RetryPolicy.new(maximum_attempts: 5)
          )
        end
      end

      WORKFLOWS = [ReleaseWorkflow].freeze
      ACTIVITIES = [RunReleases].freeze
    end
  end
end
