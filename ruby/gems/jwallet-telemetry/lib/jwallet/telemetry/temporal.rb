# frozen_string_literal: true

require "temporalio/client"
require "temporalio/contrib/open_telemetry"
require "temporalio/runtime"
require "jwallet/telemetry"

module Jwallet
  module Telemetry
    # Temporal clients whose workflows and activities stay in the trace that
    # started them, and whose SDK metrics Prometheus can read on
    # TEMPORAL_METRICS_PORT.
    module Temporal
      class << self
        def connect(address: ENV.fetch("TEMPORAL_ADDRESS", "localhost:7233"),
                    namespace: ENV.fetch("TEMPORAL_NAMESPACE", "default"), **)
          expose_sdk_metrics
          Temporalio::Client.connect(address, namespace, logger: Telemetry.logger, interceptors:, **)
        end

        def interceptors
          return [] unless Tracing.enabled?

          # Schedules (sweeps, reconciliation) start workflows without a trace;
          # always_create gives those runs one of their own.
          [Temporalio::Contrib::OpenTelemetry::TracingInterceptor.new(
            Telemetry.tracer, propagator: Tracing::PROPAGATOR, always_create_workflow_spans: true
          )]
        end

        # Readiness: does Temporal's frontend answer?
        def watch(client)
          Health.check("temporal") { client.connection.workflow_service.get_system_info(system_info_request, rpc_options:) }
          client
        end

        private

        def expose_sdk_metrics
          port = ENV.fetch("TEMPORAL_METRICS_PORT", "")
          return if port.empty? || @exposed

          @exposed = true
          prometheus = Temporalio::Runtime::PrometheusMetricsOptions.new(
            bind_address: "0.0.0.0:#{port}", counters_total_suffix: true, unit_suffix: true, durations_as_seconds: true
          )
          Temporalio::Runtime.default = Temporalio::Runtime.new(
            telemetry: Temporalio::Runtime::TelemetryOptions.new(
              logging: Temporalio::Runtime::LoggingOptions.new(log_format: Temporalio::Runtime::ConsoleLogFormat::JSON),
              metrics: Temporalio::Runtime::MetricsOptions.new(prometheus:)
            )
          )
        end

        def system_info_request = Temporalio::Api::WorkflowService::V1::GetSystemInfoRequest.new

        def rpc_options = Temporalio::Client::RPCOptions.new(timeout: 2)
      end
    end
  end
end
