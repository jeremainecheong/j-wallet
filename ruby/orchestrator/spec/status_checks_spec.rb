# frozen_string_literal: true

require "jwallet/orchestrator/status_checks"
require "socket"

RSpec.describe Jwallet::Orchestrator::StatusChecks do
  let(:v1) { Jwallet::Core::V1 }
  let(:stub) { instance_double(Jwallet::Core::V1::StatusService::Stub) }
  let(:asked) { [] }
  let(:env) { Temporalio::Testing::ActivityEnvironment.new }

  around do |example|
    saved = ENV.to_h.slice("STATUS_PROBES", "STATUS_ALERTMANAGER_URL")
    described_class.stub = stub
    example.run
  ensure
    described_class.stub = nil
    %w[STATUS_PROBES STATUS_ALERTMANAGER_URL].each { ENV[it] = saved[it] }
  end

  before do
    allow(stub).to receive(:record_status_check) do |request, **|
      asked << request
      v1::RecordStatusCheckResponse.new(troubled: ["emails"])
    end
  end

  # A server that gives every caller the same answer.
  def serving(status, body = "")
    server = TCPServer.new("127.0.0.1", 0)
    thread = Thread.new do
      loop do
        client = server.accept
        nil until client.gets.to_s.strip.empty?
        client.write("HTTP/1.1 #{status} X\r\ncontent-length: #{body.bytesize}\r\nconnection: close\r\n\r\n#{body}")
        client.close
      end
    end
    yield "http://127.0.0.1:#{server.addr[1]}"
  ensure
    thread.kill
    server.close
  end

  def check = env.run(described_class::Check.new)

  it "says which doors answered and which did not" do
    serving(200) do |fine|
      serving(503) do |broken|
        ENV["STATUS_PROBES"] = "edge_api=#{fine}/up, web=#{broken}/up,stripe_bridge=http://127.0.0.1:1/healthz"
        expect(check).to eq("troubled" => ["emails"])
      end
    end
    expect(asked.first.probes.to_h { [it.name, it.ok] }).to eq("edge_api" => true, "web" => false, "stripe_bridge" => false)
  end

  it "passes on the alerts that are firing, once each" do
    alert = { labels: { alertname: "EmailBacklog", severity: "warn", instance: "a" } }
    ENV["STATUS_PROBES"] = ""
    serving(200, JSON.generate([alert, alert])) do |url|
      ENV["STATUS_ALERTMANAGER_URL"] = url
      check
    end
    expect(asked.first.alerts.to_a).to eq([v1::FiringAlert.new(name: "EmailBacklog", severity: "warn")])
  end

  it "goes on without the alert manager when it is down or makes no sense" do
    ENV["STATUS_ALERTMANAGER_URL"] = "http://127.0.0.1:1"
    check
    serving(200, "{\"error\":1}") do |url|
      ENV["STATUS_ALERTMANAGER_URL"] = url
      check
    end
    expect(asked.map { it.alerts.to_a }).to eq([[], []])
  end
end
