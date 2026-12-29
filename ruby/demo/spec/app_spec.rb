# frozen_string_literal: true

require "rack/mock"

RSpec.describe Jwallet::Demo::App do
  let(:status) { Jwallet::Demo::Engine::Status.new(state:, percent: 40, step: "Opening the shops") }
  let(:state) { "ready" }
  let(:door) { instance_double(Jwallet::Demo::Door, merchant: { "session_token" => "ses_x" }) }
  let(:engine) { instance_double(Jwallet::Demo::Engine, status:, door:, reset: true, watch: { "cursor" => 3, "events" => [] }) }
  let(:client) { Rack::MockRequest.new(described_class.new(engine)) }

  it "opens doors for POST only" do
    expect(client.post("/enter/merchant").status).to eq(200)
    expect(client.get("/enter/merchant").status).to eq(404)
    expect(client.post("/enter/anyone").status).to eq(404)
  end

  it "tells the example website what the shop sells" do
    allow(engine).to receive(:for_sale).with("fern-and-field").and_return("tree-fund" => "abc")
    expect(JSON.parse(client.get("/website").body)).to eq("tree-fund" => "abc")
  end

  it "says how the world is doing along with what happened" do
    answer = JSON.parse(client.post("/watch", input: '{"role":"buyer","since":2}').body)
    expect(answer).to include("cursor" => 3, "state" => "ready", "percent" => 40)
    expect(engine).to have_received(:watch).with(role: "buyer", since: 2)
  end

  it "starts over for anyone at home, and only from its own machine once shared" do
    expect(client.post("/reset").status).to eq(202)
    shared = Rack::MockRequest.new(described_class.new(engine, shared: true))
    expect(shared.post("/reset", "REMOTE_ADDR" => "10.42.0.9", "HTTP_X_FORWARDED_FOR" => "127.0.0.1").status).to eq(403)
    expect(shared.post("/reset", "REMOTE_ADDR" => "127.0.0.1").status).to eq(202)
    expect(engine).to have_received(:reset).twice
    expect(JSON.parse(shared.post("/watch").body)).to include("shared" => true)
  end

  it "starts over at four in the morning where the audience lives" do
    singapore = 8 * 3600
    now = Time.utc(2026, 12, 29, 9, 43)
    expect(Jwallet::Demo::Engine.next_night(now, singapore)).to eq(Time.utc(2026, 12, 29, 20))
    expect(Jwallet::Demo::Engine.next_night(Time.utc(2026, 12, 29, 20), singapore)).to eq(Time.utc(2026, 12, 30, 20))
  end

  it "answers a broken body plainly" do
    expect(client.post("/watch", input: "{").status).to eq(400)
  end

  context "when the world is still being built" do
    let(:state) { "building" }

    it "keeps the doors shut" do
      expect(client.post("/enter/merchant").status).to eq(409)
    end
  end
end
