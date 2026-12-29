# frozen_string_literal: true

RSpec.describe Jwallet::Telemetry::Logs do
  it "carries the ids of the current trace, and fields from a Hash" do
    trace_id = nil
    lines = logged do
      Jwallet::Telemetry::Tracing.in_span("work") do |span|
        trace_id = span.context.hex_trace_id
        Jwallet::Telemetry.logger.info(event: "webhook.delivered", attempt: 2)
      end
      Jwallet::Telemetry.logger.info("outside")
    end
    expect(lines).to match([include("event" => "webhook.delivered", "attempt" => 2, "trace_id" => trace_id),
                            include("message" => "outside").and(not_include("trace_id"))])
  end

  it "masks personal data inside an exception and counts the error" do
    counter = Jwallet::Telemetry::Metrics::LOG_EVENTS
    before = counter.get(labels: { level: "error" })
    lines = logged { Jwallet::Telemetry.logger.error(RuntimeError.new("no wallet for ann@example.com")) }
    expect(lines.first["message"]).to eq("RuntimeError: no wallet for [redacted]")
    expect(counter.get(labels: { level: "error" })).to eq(before + 1)
  end
end
