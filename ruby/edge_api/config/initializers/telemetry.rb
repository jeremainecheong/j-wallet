# frozen_string_literal: true

require "grpc/health/v1/health_services_pb"
require "jwallet/telemetry/database"
require "jwallet/telemetry/grpc"

Jwallet::Telemetry.setup("edge-api") unless Rails.env.test?
Jwallet::Telemetry::Grpc.instrument_clients!
Jwallet::Shared::DbLogin.listener = Jwallet::Telemetry::Database::Login # of the ops console
ActiveSupport::Notifications.monotonic_subscribe(/\Acache_(read|write|increment|delete)\.active_support\z/) do |*event|
  CacheSpans.record(*event)
end

# Ready means core answers; a merchant or buyer request can do nothing without it.
Jwallet::Telemetry::Health.check("core") do
  stub = Grpc::Health::V1::Health::Stub.new(CoreClient.address, :this_channel_is_insecure)
  stub.check(Grpc::Health::V1::HealthCheckRequest.new, deadline: Time.now + 2).status == :SERVING
end

# In production the telemetry middleware writes one line per request, without
# parameters. Rails' own request lines would repeat it and print them.
if Rails.env.production?
  Rails.application.config.middleware.delete Rails::Rack::Logger
  ActiveSupport.on_load(:action_controller) { ActionController::LogSubscriber.detach_from(:action_controller) }
end
