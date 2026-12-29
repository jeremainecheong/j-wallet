# frozen_string_literal: true

require "json"
require "stringio"
require "jwallet/telemetry/rack"
require "jwallet/telemetry/grpc"
require "jwallet/telemetry/database"
require "jwallet/telemetry/temporal"

# Finished spans land here instead of going to a collector.
SPANS = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
OpenTelemetry::SDK.configure do |config|
  config.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(SPANS))
  config.propagators = [Jwallet::Telemetry::Tracing::PROPAGATOR]
end

module TelemetryHelpers
  # Runs the block with the telemetry logger captured; returns parsed lines.
  def logged
    io = StringIO.new
    before = Jwallet::Telemetry.logger
    Jwallet::Telemetry.logger = Jwallet::Telemetry::Logs.logger(io)
    yield
    io.string.lines.map { |line| JSON.parse(line) }
  ensure
    Jwallet::Telemetry.logger = before
  end
end

RSpec::Matchers.define_negated_matcher :not_include, :include

RSpec.configure do |config|
  config.include TelemetryHelpers
  config.disable_monkey_patching!
  config.order = :random
  config.before do
    SPANS.reset
    Jwallet::Telemetry::Health.reset!
  end
end
