# frozen_string_literal: true

require "grpc"
require "jwallet_proto"

module Jwallet
  module Orchestrator
    # gRPC stubs for core, the single writer of money. Activities reach core
    # only through these; tests replace them with fakes.
    module CoreClient
      class << self
        def payouts
          @payouts ||= Jwallet::Core::V1::PayoutsService::Stub.new(address, :this_channel_is_insecure)
        end

        attr_writer :payouts

        def address = ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051")
      end
    end
  end
end
