# frozen_string_literal: true

require "grpc"
require "grpc/health/checker"
require "jwallet/telemetry/grpc"
require_relative "wallet_service"
require_relative "orders_service"
require_relative "merchants_service"
require_relative "onboarding_service"
require_relative "card_payments_service"
require_relative "funds_service"
require_relative "disputes_service"
require_relative "payouts_service"
require_relative "refunds_service"
require_relative "webhooks_service"
require_relative "funding_service"
require_relative "identity_service"
require_relative "buyers_service"
require_relative "emails_service"
require_relative "accounts_service"
require_relative "operators_service"
require_relative "database_errors"

module Jwallet
  module Core
    # Boots the core gRPC server: the standard health service plus one
    # service per domain as each phase lands.
    class Server
      SERVICE_NAME = "jwallet.core.v1"

      def initialize(port: Integer(ENV.fetch("CORE_GRPC_PORT", "50051")), services: nil)
        @port = port
        @services = services
        # Outermost first: telemetry sees the status DatabaseErrors settles on.
        interceptors = [Telemetry::Grpc::ServerInterceptor.new, DatabaseErrors.new]
        @server = GRPC::RpcServer.new(pool_size: Core.threads, interceptors:)
        @health = Grpc::Health::Checker.new
      end

      attr_reader :health

      def start
        @server.add_http2_port("0.0.0.0:#{@port}", :this_port_is_insecure)
        @server.handle(@health)
        services = @services ||
                   [WalletService.new, OrdersService.new, MerchantsService.new, FundsService.new, PayoutsService.new,
                    CardPaymentsService.new, RefundsService.new, WebhooksService.new, DisputesService.new, FundingService.new,
                    OnboardingService.new, IdentityService.new, BuyersService.new, AccountsService.new,
                    OperatorsService.new, EmailsService.new]
        services.each { |service| @server.handle(service) }
        @health.set_status_for_services(Grpc::Health::V1::HealthCheckResponse::ServingStatus::SERVING, "", SERVICE_NAME)
        mark_not_serving_on_exit
        Telemetry.logger.info(event: "core.listening", port: @port)
        @server.run_till_terminated_or_interrupted(%w[INT TERM])
      end

      private

      def mark_not_serving_on_exit
        at_exit { @health.set_status_for_services(Grpc::Health::V1::HealthCheckResponse::ServingStatus::NOT_SERVING, "", SERVICE_NAME) }
      end
    end
  end
end
