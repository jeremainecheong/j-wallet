# frozen_string_literal: true

require "grpc"
require "jwallet_proto"

module Jwallet
  module Orchestrator
    module Payouts
      # The gRPC stub for core's PayoutsService. Core is the single writer of
      # money; payout activities reach it only through this. Specs replace it.
      module CoreStub
        class << self
          def payouts
            @payouts ||= Jwallet::Core::V1::PayoutsService::Stub.new(ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                                                     :this_channel_is_insecure)
          end

          attr_writer :payouts
        end
      end
    end
  end
end
