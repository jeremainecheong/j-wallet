# frozen_string_literal: true

require "grpc"
require "grpc/health/checker"
require "jwallet/telemetry/grpc"
require_relative "wallet_service"
require_relative "orders_service"
require_relative "payment_links_service"
require_relative "merchants_service"
require_relative "onboarding_service"
require_relative "card_payments_service"
require_relative "funds_service"
require_relative "discounts_service"
require_relative "deals_service"
require_relative "gift_cards_service"
require_relative "prepaid_service"
require_relative "disputes_service"
require_relative "payouts_service"
require_relative "refunds_service"
require_relative "rewards_service"
require_relative "customers_service"
require_relative "subscriptions_service"
require_relative "savings_service"
require_relative "schedules_service"
require_relative "spending_service"
require_relative "webhooks_service"
require_relative "funding_service"
require_relative "bank_topups_service"
require_relative "identity_service"
require_relative "buyers_service"
require_relative "billing_service"
require_relative "emails_service"
require_relative "accounts_service"
require_relative "operators_service"
require_relative "support_service"
require_relative "help_desk_service"
require_relative "status_service"
require_relative "ledger_log_service"
require_relative "personal_data_service"
require_relative "money_requests_service"
require_relative "tax_service"
require_relative "reports_service"
require_relative "till_service"
require_relative "store_service"
require_relative "locations_service"
require_relative "staff_service"
require_relative "passkeys_service"
require_relative "push_service"
require_relative "invoices_service"
require_relative "risk_service"
require_relative "features_service"
require_relative "database_errors"
require_relative "caller_auth"
require_relative "request_origin"
require_relative "reports_metrics"
require_relative "risk_metrics"
require_relative "group_metrics"
require_relative "reserve"
require_relative "feature_watch"
require_relative "right_cell"
require_relative "tape_recorder"
require_relative "tape_service"
require_relative "near_data"

module Jwallet
  module Core
    # Boots the core gRPC server: the standard health service plus one
    # service per domain as each phase lands.
    class Server
      SERVICE_NAME = "jwallet.core.v1"
      SERVICES = [PushService, WalletService, OrdersService, PaymentLinksService, MerchantsService, FundsService, PayoutsService,
                  CardPaymentsService, RefundsService, WebhooksService, DisputesService, FundingService, OnboardingService,
                  IdentityService, BuyersService, AccountsService, OperatorsService, EmailsService, BillingService,
                  MoneyRequestsService, BankTopupsService, TillService, PasskeysService, RewardsService,
                  LocationsService, CustomersService, DiscountsService, SubscriptionsService,
                  StaffService, SavingsService, SchedulesService, SpendingService, TaxService, StoreService,
                  InvoicesService, ReportsService, SupportService, PrepaidService, DealsService, GiftCardsService,
                  RiskService, StatusService, LedgerLogService, TapeService,
                  HelpDeskService, PersonalDataService, FeaturesService].freeze

      # How long requests already running may take to finish once core is told
      # to stop. gRPC's default of one second cuts off payments under load.
      DRAIN_SECONDS = 10

      # Callers look up core's copies when they connect, so a connection must end
      # now and then for them to find a new copy. gRPC ends it between calls.
      # Callers also check every 10 seconds that a copy still answers.
      CONNECTIONS = { "grpc.max_connection_age_ms" => 60_000, "grpc.max_connection_age_grace_ms" => 30_000,
                      "grpc.http2.min_ping_interval_without_data_ms" => 5_000 }.freeze

      # auth runs before any code of ours that acts on the request, so an
      # unknown caller is refused and only counted.
      def initialize(port: Integer(ENV.fetch("CORE_GRPC_PORT", "50051")), services: nil, auth: CallerAuth.from_env)
        @port = port
        @services = services
        # Outermost first: telemetry counts refused callers and sees the status
        # DatabaseErrors settles on. It never records call metadata (tokens).
        # DatabaseErrors stays last: it may run a call twice, and gRPC would skip
        # whatever came after it the second time. FeatureWatch comes before
        # RightCell: asking in the wrong cell is no fault of a feature.
        @tape = Tape.new
        interceptors = [Telemetry::Grpc::ServerInterceptor.new, auth, TapeRecorder.new(@tape), Reserve.new, RequestOrigin.new,
                        FeatureWatch.new, RightCell.new, DatabaseErrors.new]
        @server = GRPC::RpcServer.new(pool_size: Core.threads, poll_period: DRAIN_SECONDS, interceptors:,
                                      server_args: CONNECTIONS)
        @health = Grpc::Health::Checker.new
      end

      attr_reader :health

      def start
        # A missing key stops core here, not the first request that needs it.
        Jwallet::Shared::FieldCipher.default
        ::Risk.mode
        ::Risk.observer = RiskMetrics
        ::Reports::Analytics.observer = ReportsMetrics
        ::Reports::Analytics.use_clickhouse
        Jwallet::Shared::GroupCommit.observer = GroupMetrics
        WebhookDispatcher.secrets
        ::Features.observer = FeatureWatch::Observer
        ::Features::Live.watch!
        @server.add_http2_port("0.0.0.0:#{@port}", :this_port_is_insecure)
        @server.handle(@health)
        (@services || SERVICES.map { it == TapeService ? it.new(@tape) : it.new }).each { |service| @server.handle(service) }
        @health.set_status_for_services(Grpc::Health::V1::HealthCheckResponse::ServingStatus::SERVING, "", SERVICE_NAME)
        NearData.start(@health)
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
