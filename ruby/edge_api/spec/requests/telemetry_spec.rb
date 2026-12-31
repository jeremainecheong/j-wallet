# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Request telemetry", type: :request do
  def requests(route) = Jwallet::Telemetry::Metrics::HTTP.values.select { |labels, _| labels[:route] == route }

  it "names a GraphQL request after the field it asked for" do
    post "/graphql", params: { query: "query Mine { nope: __typename }" }, as: :json
    post "/graphql", params: { query: "mutation { approveOrder { x } }" }, as: :json
    expect(requests("/graphql invalid")).not_to be_empty
    expect(requests("/graphql approveOrder")).not_to be_empty
  end

  it "names a REST request after its route, never its path" do
    get "/v1/orders/11111111-1111-4111-8111-111111111111"
    expect(requests("/v1/orders/:id")).not_to be_empty
    expect(Jwallet::Telemetry::Metrics::HTTP.values.keys.map { it[:route] }).not_to include(/1111/)
  end

  it "shows what it asked Redis in the request's trace, without the key" do
    exporter = OpenTelemetry::SDK::Trace::Export::InMemorySpanExporter.new
    provider = OpenTelemetry::SDK::Trace::TracerProvider.new
    provider.add_span_processor(OpenTelemetry::SDK::Trace::Export::SimpleSpanProcessor.new(exporter))
    allow(Jwallet::Telemetry).to receive(:tracer).and_return(provider.tracer("spec"))
    Rails.cache.read("address:203.0.113.9") # outside a request nobody asks
    Jwallet::Telemetry::Tracing.in_span("request") { Rails.cache.read("address:203.0.113.9") }
    asked = exporter.finished_spans.find { it.name == "redis read" }
    expect(exporter.finished_spans.map(&:name)).to eq(["redis read", "request"])
    expect(asked.attributes).to eq("db.system.name" => "redis", "jwallet.cache_hit" => false)
  end
end
