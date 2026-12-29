# frozen_string_literal: true

require "grpc"
require "jwallet_proto"
require "temporalio/activity"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Recovery
      # Asks core to end funding plans that were approved but never executed,
      # because the checkout died between the two calls, and to reopen their
      # orders. No workflow is involved and no money was claimed.
      class FundingPlans < Temporalio::Activity::Definition
        activity_name "RecoverFundingPlans"

        # Execution follows approval within a second in edge_api; its own
        # retries are over long before this.
        MIN_AGE = 900

        def initialize(stub: nil)
          super()
          @stub = stub
        end

        def execute(_input = {})
          request = Jwallet::Core::V1::ExpireFundingPlansRequest.new(older_than_seconds: MIN_AGE)
          expired = stub.expire_funding_plans(request).expired
          { "found" => expired, "resumed" => expired }
        end

        private

        def stub
          @stub ||= Jwallet::Core::V1::FundingService::Stub.new(ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                                                :this_channel_is_insecure)
        end
      end
    end
  end
end
