# frozen_string_literal: true

require "jwallet_proto"
require "jwallet/core_stub"
require "temporalio/activity"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Recovery
      # Asks core to end rewards whose time is up, which gives the money set
      # aside for them back to the shops. It rides on the sweep because it is
      # the same kind of work: rows that wait for someone to come by.
      class Rewards < Temporalio::Activity::Definition
        activity_name "ExpireRewards"

        PAGE = 200
        MAX_PAGES = 50

        def initialize(stub: nil)
          super()
          @stub = stub
        end

        def execute(_input = {})
          total = 0
          MAX_PAGES.times do
            expired = stub.expire_rewards(Jwallet::Core::V1::ExpireRewardsRequest.new(limit: PAGE)).expired
            total += expired
            break if expired < PAGE
          end
          { "found" => total, "resumed" => total }
        end

        private

        def stub
          @stub ||= Jwallet::CoreStub.build(Jwallet::Core::V1::RewardsService,
                                            ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"), caller: "orchestrator")
        end
      end
    end
  end
end
