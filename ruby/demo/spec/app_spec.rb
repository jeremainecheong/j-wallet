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

  it "hands out a sale to follow, and says how it is going" do
    follow = instance_double(Jwallet::Demo::Follow, look: nil)
    allow(engine).to receive(:follow).and_return(follow)
    allow(follow).to receive(:start).with(visitor: "203.0.113.9").and_return({ "order_id" => "o1" }, 12)
    sold = Array.new(2) { client.post("/sales", input: '{"visitor":"203.0.113.9"}') }
    expect(sold.map { [it.status, JSON.parse(it.body)] })
      .to eq([[201, { "order_id" => "o1" }], [429, { "error" => "visitor", "wait" => 12 }]])
    allow(follow).to receive(:look).with("o1").and_return({ "paid" => false, "payment_id" => nil })
    expect(client.get("/sales/o1").status).to eq(200)
    expect(client.get("/sales/o2").status).to eq(404)
  end

  it "has no sale to follow while the world is being built" do
    allow(engine).to receive(:follow).and_return(nil)
    expect([client.post("/sales", input: "{}").status, client.get("/sales/o1").status]).to eq([409, 404])
  end

  it "starts a chase, or says when, and tells how far it has come" do
    chase = Jwallet::Demo::Chase.new(db: nil)
    chases = instance_double(Jwallet::Demo::Chases, look: nil)
    allow(engine).to receive(:chases).and_return(chases)
    allow(chases).to receive(:look).with(chase.id).and_return(chase)
    allow(chases).to receive(:start).with(visitor: "203.0.113.9").and_return(chase, ["visitor", 9])
    begun = Array.new(2) { client.post("/chases", input: '{"visitor":"203.0.113.9"}') }
    expect(begun.map { [it.status, JSON.parse(it.body)] })
      .to eq([[201, { "id" => chase.id }], [429, { "error" => "visitor", "wait" => 9 }]])
    expect(JSON.parse(client.get("/chases/#{chase.id}").body)).to include("over" => false, "hops" => [], "stops_at" => 60)
    expect(client.get("/chases/x").status).to eq(404)
    allow(engine).to receive(:chases).and_return(nil)
    expect(client.post("/chases").status).to eq(409)
  end

  describe "trips across the map" do
    let(:trips) { instance_double(Jwallet::Demo::Trips, look: nil, report: nil) }
    let(:trip) { Jwallet::Demo::Trip.new(way: "card", order_id: "o1") }

    before { allow(engine).to receive(:trips).and_return(trips) }

    def set_off(way = "card") = client.post("/trips", input: JSON.generate({ way:, visitor: "203.0.113.9" }))

    it "sends one off, or says when" do
      allow(trips).to receive(:start).with(way: "card", visitor: "203.0.113.9").and_return(trip, ["visitor", 9])
      expect(set_off.then { [it.status, JSON.parse(it.body)] })
        .to eq([201, JSON.parse(JSON.generate(trip.ticket))])
      expect(set_off.then { [it.status, JSON.parse(it.body)] }).to eq([429, { "error" => "visitor", "wait" => 9 }])
      expect(set_off("cheque").status).to eq(400)
    end

    it "says how far one has come" do
      allow(trips).to receive(:look).with(id: trip.id).and_return(trip)
      expect(JSON.parse(client.get("/trips?id=#{trip.id}").body)).to include("way" => "card", "over" => false, "spans" => [])
      expect(client.get("/trips").status).to eq(404)
    end

    it "takes what the services report, and drops it while there is no world" do
      expect(client.post("/v1/traces", input: "x", "HTTP_CONTENT_ENCODING" => "gzip").status).to eq(200)
      expect(trips).to have_received(:report).with("x", encoding: "gzip")
      allow(trips).to receive(:report).and_raise(Zlib::GzipFile::Error)
      expect(client.post("/v1/traces", input: "x").status).to eq(400)
      allow(engine).to receive(:trips).and_return(nil)
      expect(client.post("/v1/traces", input: "x").status).to eq(200)
    end
  end

  describe "bursts" do
    let(:bursts) { instance_double(Jwallet::Demo::Bursts) }
    let(:refused) { Jwallet::Demo::Bursts::Refused }

    before { allow(engine).to receive(:bursts).and_return(bursts) }

    def fire(**asked)
      client.post("/bursts", input: JSON.generate({ size: 100, trouble: "none", visitor: "203.0.113.9" }.merge(asked)))
    end

    it "fires only the kinds there are" do
      expect([fire(size: 5000), fire(size: "100"), fire(trouble: "drop table")].map(&:status)).to eq([400, 400, 400])
    end

    it "says why not, and when" do
      allow(bursts).to receive(:fire).and_return(refused.new(why: "busy", wait: 0, id: "b1"),
                                                 refused.new(why: "visitor", wait: 40, id: nil))
      expect(fire.then { [it.status, JSON.parse(it.body)] }).to eq([409, { "error" => "busy", "id" => "b1" }])
      expect(fire.then { [it.status, JSON.parse(it.body)] }).to eq([429, { "error" => "visitor", "wait" => 40 }])
    end

    it "counts a whole IPv6 network as one visitor" do
      allow(bursts).to receive(:fire).and_return(refused.new(why: "busy", wait: 0, id: nil))
      fire(visitor: "2001:db8:1:2:3::4")
      expect(bursts).to have_received(:fire).with(size: 100, trouble: "none", visitor: "2001:db8:1:2::")
    end

    it "tells what is new since the last look" do
      allow(bursts).to receive(:look).and_return({ ready: true })
      client.get("/bursts?id=b1&answers=40&samples=-3")
      expect(bursts).to have_received(:look).with(id: "b1", answers: 40, samples: 0)
    end

    it "has none while the world is being built" do
      allow(engine).to receive(:bursts).and_return(nil)
      expect(client.get("/bursts").status).to eq(409)
    end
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
