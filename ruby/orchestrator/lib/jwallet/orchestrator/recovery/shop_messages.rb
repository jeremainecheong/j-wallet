# frozen_string_literal: true

require "jwallet_proto"
require "jwallet/core_stub"
require "temporalio/activity"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Recovery
      # Goes round the shops that have a message to send by itself, or a large
      # one still going out. Core decides who is due and sends each message
      # once, so a round that stops halfway is finished by the next.
      class ShopMessages < Temporalio::Activity::Definition
        activity_name "SendShopMessages"

        MAX_SHOPS = 5_000

        def initialize(stub: nil)
          super()
          @stub = stub
        end

        def execute(_input = {})
          shops = sent = 0
          after = ""
          while shops < MAX_SHOPS
            done = stub.run_customer_messages(Jwallet::Core::V1::RunCustomerMessagesRequest.new(after_merchant_id: after))
            sent += done.sent
            after = done.next_merchant_id
            break if after.empty?

            shops += 1
            Temporalio::Activity::Context.current.heartbeat(shops) if Temporalio::Activity::Context.exist?
          end
          { "found" => shops, "resumed" => sent }
        end

        private

        def stub
          @stub ||= Jwallet::CoreStub.build(Jwallet::Core::V1::CustomersService,
                                            ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"), caller: "orchestrator")
        end
      end
    end
  end
end
