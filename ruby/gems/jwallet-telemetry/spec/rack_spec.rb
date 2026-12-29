# frozen_string_literal: true

require "rack/test"

RSpec.describe Jwallet::Telemetry::Rack do
  include Rack::Test::Methods

  let(:inner) { ->(_env) { [200, {}, ["ok"]] } }
  let(:app) { described_class.new(inner, routes: { "/pay" => "/pay" }) }

  def requests(**labels) = Jwallet::Telemetry::Metrics::HTTP.get(labels:)["+Inf"]

  it "continues the caller's trace and names the span after the route" do
    header "traceparent", "00-#{'a' * 32}-#{'b' * 16}-01"
    logged { post "/pay" }
    expect(SPANS.finished_spans.first).to have_attributes(name: "POST /pay", hex_trace_id: "a" * 32, hex_parent_span_id: "b" * 16)
  end

  it "starts its own trace when the header is malformed" do
    header "traceparent", "nonsense"
    logged { post "/pay" }
    expect(SPANS.finished_spans.first.hex_trace_id).to match(/\A\h{32}\z/)
  end

  it "never logs the query string and never uses an unknown path as a label" do
    lines = logged { get "/pay/4242?email=ann@example.com" }
    expect(lines.first).to include("route" => "unmatched")
    expect(lines.first.values.join(" ")).not_to match(/ann@|4242/)
  end

  it "lets the app report a failure that was served as 200" do
    reporting = lambda do |env|
      env.merge!(described_class::OPERATION => "approveOrder", described_class::OUTCOME => "error",
                 described_class::IDS => { "order_id" => "o1" })
      inner.call(env)
    end
    labels = { method: "POST", route: "/pay approveOrder", outcome: "error" }
    before = requests(**labels)
    lines = logged do
      described_class.new(reporting, routes: { "/pay" => "/pay" }).call(Rack::MockRequest.env_for("/pay", method: "POST"))
    end
    expect(requests(**labels)).to eq(before + 1)
    expect(lines.first).to include("order_id" => "o1", "outcome" => "error")
    expect(SPANS.finished_spans.first.attributes).to include("jwallet.order_id" => "o1")
  end

  it "counts an exception as an error and raises it on" do
    failing = described_class.new(->(_env) { raise "boom" }, routes: { "/pay" => "/pay" })
    labels = { method: "GET", route: "/pay", outcome: "error" }
    before = requests(**labels)
    logged { expect { failing.call(Rack::MockRequest.env_for("/pay")) }.to raise_error("boom") }
    expect(requests(**labels)).to eq(before + 1)
  end

  it "ignores probes" do
    expect(logged { get "/healthz" }).to be_empty
    expect(SPANS.finished_spans).to be_empty
  end
end
