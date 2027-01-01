# frozen_string_literal: true

require "net/http"

RSpec.describe Jwallet::Telemetry::Health do
  let(:admin) { Jwallet::Telemetry::AdminServer }

  it "is live but not ready while a dependency is down" do
    described_class.check("database") { raise "connection refused to db.internal" }
    expect(admin.respond("GET", "/healthz").first).to eq(200)
    status, _, body = admin.respond("GET", "/readyz")
    expect(status).to eq(503)
    expect(JSON.parse(body)).to eq("status" => "failing", "checks" => { "database" => "failing" })
  end

  it "is not live once a loop stops finishing passes" do
    described_class.watch_loop("sweep", max_age: 0.05)
    expect(admin.respond("GET", "/healthz").first).to eq(200)
    sleep 0.1
    expect(admin.respond("GET", "/healthz").first).to eq(503)
    Jwallet::Telemetry::Metrics.beat("sweep")
    expect(admin.respond("GET", "/healthz").first).to eq(200)
  end

  it "serves metrics over HTTP, and nothing else" do
    port = admin.start(0, host: "127.0.0.1")
    response = Net::HTTP.get_response(URI("http://127.0.0.1:#{port}/metrics"))
    expect(response.body).to include("jwallet_db_transaction_retries_total")
    started = response.body[/^jwallet_process_start_time_seconds(?:\{[^}]*\})? (\S+)$/, 1].to_f
    expect(started).to be_between(Time.now.to_f - 600, Time.now.to_f)
    expect(Net::HTTP.get_response(URI("http://127.0.0.1:#{port}/secrets")).code).to eq("404")
  end
end
