# frozen_string_literal: true

require "opentelemetry"
require_relative "telemetry/redactor"
require_relative "telemetry/logs"
require_relative "telemetry/metrics"
require_relative "telemetry/health"
require_relative "telemetry/admin_server"
require_relative "telemetry/tracing"
require_relative "telemetry/profiler"

module Jwallet
  # What a service needs to be operated: JSON logs without personal data,
  # traces that follow one payment across services, Prometheus metrics, and
  # health checks. A service calls setup once at boot:
  #
  #   Jwallet::Telemetry.setup("core")
  #
  # Integrations are separate files, loaded by the services that need them:
  # telemetry/rack, telemetry/grpc, telemetry/temporal, telemetry/database.
  #
  # Settings (all optional):
  #   OTEL_EXPORTER_OTLP_ENDPOINT  where traces go; unset = no tracing at all
  #   OTEL_TRACES_SAMPLER(_ARG)    standard OpenTelemetry sampling settings
  #   METRICS_PORT                 serves /metrics, /healthz, /readyz; unset = off
  #   METRICS_DIR                  share metrics between forked processes
  #   PYROSCOPE_SERVER_ADDRESS     where profiles go; unset = no profiling at all
  #   PROFILE_HZ                   how often to look, 19 times a second by default
  #   LOG_LEVEL                    default INFO
  #
  # Telemetry must never break or slow a payment: exporting is batched in the
  # background and drops data when the collector is away.
  module Telemetry
    class << self
      attr_reader :service

      def setup(service, metrics_port: ENV.fetch("METRICS_PORT", nil))
        @service = service
        Tracing.setup(service)
        Profiler.start(service)
        AdminServer.start(Integer(metrics_port)) unless metrics_port.to_s.empty?
        self
      end

      def logger
        @logger ||= Logs.logger
      end

      attr_writer :logger

      def tracer
        OpenTelemetry.tracer_provider.tracer("jwallet")
      end
    end
  end
end
