# frozen_string_literal: true

require "grpc/health/checker"

# A real server and client in one process: the trace must cross the wire.
RSpec.describe Jwallet::Telemetry::Grpc do
  let(:server) { GRPC::RpcServer.new(pool_size: 2, interceptors: [described_class::ServerInterceptor.new]) }
  let(:port) { server.add_http2_port("127.0.0.1:0", :this_port_is_insecure) }
  let(:stub) { Grpc::Health::V1::Health::Stub.new("127.0.0.1:#{port}", :this_channel_is_insecure) }

  around do |example|
    described_class.instrument_clients!
    port
    health = Grpc::Health::Checker.new
    health.add_status("up", :SERVING)
    server.handle(health)
    thread = Thread.new { server.run }
    server.wait_till_running
    example.run
  ensure
    server.stop
    thread.join
  end

  # The server ends its span just after the client has its answer.
  def span(prefix)
    50.times do
      found = SPANS.finished_spans.find { |finished| finished.name.start_with?(prefix) }
      return found if found

      sleep 0.01
    end
  end

  def check(service) = stub.check(Grpc::Health::V1::HealthCheckRequest.new(service:))

  it "puts the server's span under the client's" do
    check("up")
    client = span("call")
    expect(span("core")).to have_attributes(trace_id: client.trace_id, parent_span_id: client.span_id)
  end

  it "counts a refusal by its status code without calling it our error" do
    labels = { rpc: "Checker/check", code: "NOT_FOUND" }
    metric = Jwallet::Telemetry::Metrics::GRPC_SERVER
    before = metric.get(labels:)["+Inf"]
    lines = logged { expect { check("missing") }.to raise_error(GRPC::NotFound) }
    expect(metric.get(labels:)["+Inf"]).to eq(before + 1)
    expect(lines).to be_empty
  end
end
