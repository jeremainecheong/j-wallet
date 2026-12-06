# frozen_string_literal: true

require "grpc"
require "grpc/health/checker"

module Jwallet
  module Core
    # Boots the core gRPC server. Domain services register here as each phase
    # lands; phase 0 serves only the standard gRPC health service.
    class Server
      SERVICE_NAME = "jwallet.core.v1"

      def initialize(port: Integer(ENV.fetch("CORE_GRPC_PORT", "50051")))
        @port = port
        @server = GRPC::RpcServer.new
        @health = Grpc::Health::Checker.new
      end

      attr_reader :health

      def start
        @server.add_http2_port("0.0.0.0:#{@port}", :this_port_is_insecure)
        @server.handle(@health)
        @health.set_status_for_services(Grpc::Health::V1::HealthCheckResponse::ServingStatus::SERVING, "", SERVICE_NAME)
        mark_not_serving_on_exit
        warn "core listening on :#{@port}"
        @server.run_till_terminated_or_interrupted(%w[INT TERM])
      end

      private

      def mark_not_serving_on_exit
        at_exit { @health.set_status_for_services(Grpc::Health::V1::HealthCheckResponse::ServingStatus::NOT_SERVING, "", SERVICE_NAME) }
      end
    end
  end
end
