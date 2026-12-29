# frozen_string_literal: true

require "grpc"
require "json"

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

    # Core being restarted, or its database, should cost a caller a pause and
    # not an error. gRPC's own retries do that: the same bytes are sent again
    # after about 0.25, 0.5, 1 and 2 seconds, inside the caller's deadline.
    #
    # Only calls that are safe to repeat are: reads, opening a wallet, and requests that carry
    # an idempotency key, which core runs once however often they arrive.
    # Everything else (a sign-in code, a new API key) fails as before.
    # Throttling stops the retries when most calls fail, so a core that is
    # struggling is not sent several times the work.
    RETRY = { maxAttempts: 5, initialBackoff: "0.25s", maxBackoff: "2s", backoffMultiplier: 2,
              retryableStatusCodes: ["UNAVAILABLE"] }.freeze
    THROTTLING = { maxTokens: 1000, tokenRatio: 1 }.freeze
    HARMLESS = /\A((Get|List|Find|Authenticate|Preview|Explain)[A-Z]|OpenWallet\z)/

    # gRPC waits longer after every failed connection, up to two minutes. Core
    # would be back while its callers still slept.
    RECONNECT = { "grpc.initial_reconnect_backoff_ms" => 100, "grpc.min_reconnect_backoff_ms" => 1_000,
                  "grpc.max_reconnect_backoff_ms" => 1_000 }.freeze

    module_function

    # interceptors: the caller's own, for what else its requests carry.
    def build(service, address, caller:, interceptors: [])
      token = tokens(caller).first
      interceptors = [CallerToken.new(token), *interceptors] if token
      service::Stub.new(address, :this_channel_is_insecure, interceptors:, channel_args: channel_args(service::Service))
    end

    def channel_args(service)
      names = repeatable(service).map { |method| { service: service.service_name, method: } }
      return RECONNECT if names.empty?

      config = { methodConfig: [{ name: names, retryPolicy: RETRY }], retryThrottling: THROTTLING }
      RECONNECT.merge("grpc.service_config" => JSON.generate(config))
    end

    # The names of the service's calls that may be sent twice.
    def repeatable(service)
      service.rpc_descs.filter_map do |name, desc|
        name.to_s if name.to_s.match?(HARMLESS) || desc.input.descriptor.lookup("idempotency")
      end
    end

    def tokens(caller, env: ENV) = env.fetch("CORE_TOKEN_#{caller.upcase}", "").split(",").map(&:strip).reject(&:empty?)
  end
end
