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

    # An address may stand for several copies of core: "dns:///name:50051", or
    # "10.0.0.1:50051,10.0.0.2:50051". Calls take turns, and one that finds
    # its copy gone is sent to the next.
    TAKE_TURNS = [{ round_robin: {} }].freeze

    # Ask who the copies are again as soon as one is lost (gRPC waits 30
    # seconds), and drop a copy whose machine has stopped answering.
    COPIES = { "grpc.dns_min_time_between_resolutions_ms" => 1_000, "grpc.keepalive_time_ms" => 10_000,
               "grpc.keepalive_timeout_ms" => 3_000 }.freeze

    # gRPC waits longer after every failed connection, up to two minutes. Core
    # would be back while its callers still slept.
    RECONNECT = { "grpc.initial_reconnect_backoff_ms" => 100, "grpc.min_reconnect_backoff_ms" => 1_000,
                  "grpc.max_reconnect_backoff_ms" => 1_000 }.freeze

    module_function

    # interceptors: the caller's own, for what else its requests carry.
    # With CORE_CELLS the stub stands for every cell and the address is not used.
    def build(service, address, caller:, interceptors: [])
      cells = Cells.configured
      return connect(service, address, caller:, interceptors:) if cells.empty?

      Cells.new(service::Service, cells.transform_values { connect(service, it, caller:, interceptors:) })
    end

    def connect(service, address, caller:, interceptors: [])
      token = tokens(caller).first
      interceptors = [CallerToken.new(token), *interceptors] if token
      address = "ipv4:#{address}" if address.include?(",")
      service::Stub.new(address, :this_channel_is_insecure, interceptors:, channel_args: channel_args(service::Service))
    end

    def channel_args(service)
      names = repeatable(service).map { |method| { service: service.service_name, method: } }
      config = { loadBalancingConfig: TAKE_TURNS }
      config.merge!(methodConfig: [{ name: names, retryPolicy: RETRY }], retryThrottling: THROTTLING) if names.any?
      { **RECONNECT, **COPIES, "grpc.service_config" => JSON.generate(config) }
    end

    # The names of the service's calls that may be sent twice.
    def repeatable(service)
      service.rpc_descs.filter_map do |name, desc|
        name.to_s if name.to_s.match?(HARMLESS) || desc.input.descriptor.lookup("idempotency")
      end
    end

    # The same question about a call that core is answering: its request, and
    # the name of the method that serves it (:get_balance).
    def harmless_twice?(request, method)
      method.to_s.split("_").map(&:capitalize).join.match?(HARMLESS) ||
        (request.class.respond_to?(:descriptor) && !request.class.descriptor.lookup("idempotency").nil?)
    end

    def tokens(caller, env: ENV) = env.fetch("CORE_TOKEN_#{caller.upcase}", "").split(",").map(&:strip).reject(&:empty?)
  end
end

require_relative "core_cells"
