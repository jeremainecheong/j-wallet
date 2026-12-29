# frozen_string_literal: true

require "grpc"

module Jwallet
  # Builds gRPC stubs for core that prove which service is calling. Core
  # refuses any call without a caller token.
  #
  #   Jwallet::CoreStub.build(Jwallet::Core::V1::OrdersService, "core:50051", caller: "edge_api")
  #
  # The token comes from CORE_TOKEN_<CALLER>. While a token is being replaced
  # it holds "new,old": core accepts both and callers send the first.
  module CoreStub
    # Adds the caller's token to every request.
    class CallerToken < GRPC::ClientInterceptor
      def initialize(token)
        super()
        @header = "Bearer #{token}".freeze
      end

      def request_response(metadata: nil, **)
        metadata["authorization"] = @header
        yield
      end
    end

    module_function

    def build(service, address, caller:)
      token = tokens(caller).first
      interceptors = token ? [CallerToken.new(token)] : []
      service::Stub.new(address, :this_channel_is_insecure, interceptors:)
    end

    def tokens(caller, env: ENV) = env.fetch("CORE_TOKEN_#{caller.upcase}", "").split(",").map(&:strip).reject(&:empty?)
  end
end
