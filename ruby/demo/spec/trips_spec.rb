# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Trips do
  proto = Opentelemetry::Proto
  let(:db) { Sequel.mock }
  let(:actions) { instance_double(Jwallet::Demo::Actions, order: "order-1", db:) }
  let(:trips) { described_class.new(actions:, shared: true) }

  def set_off(visitor: "a", way: "card") = trips.start(way:, visitor:)

  define_method(:sent) do |trace, name, from: 1_000_000, to: 3_500_000, **attributes|
    values = attributes.map do |key, value|
      kind = value.is_a?(Integer) ? { int_value: value } : { string_value: value }
      proto::Common::V1::KeyValue.new(key: key.to_s, value: proto::Common::V1::AnyValue.new(**kind))
    end
    span = proto::Trace::V1::Span.new(trace_id: [trace].pack("H*"), span_id: [format("%016x", name.sum)].pack("H*"), name:,
                                      start_time_unix_nano: from, end_time_unix_nano: to, attributes: values)
    service = proto::Common::V1::KeyValue.new(key: "service.name", value: proto::Common::V1::AnyValue.new(string_value: "core"))
    described_class::Report.encode(
      described_class::Report.new(resource_spans: [proto::Trace::V1::ResourceSpans.new(
        resource: proto::Resource::V1::Resource.new(attributes: [service]),
        scope_spans: [proto::Trace::V1::ScopeSpans.new(spans: [span])]
      )])
    )
  end

  it "keeps what the services say about its own payments, in milliseconds, and nothing else" do
    trip = set_off
    trips.report(sent(trip.id, "core CardPayments/start", "jwallet.event_id" => "e1", "jwallet.order_id" => "o1"))
    trips.report(Zlib.gzip(sent(trip.id, "db transaction", from: 2_000_000, to: 3_000_000)), encoding: "gzip")
    trips.report(sent("ab" * 16, "somebody else's"))
    expect(trip.to_h[:spans].map { it.slice(:service, :name, :from, :to, :facts) }).to eq(
      [{ service: "core", name: "core CardPayments/start", from: 0.0, to: 2.5, facts: { "event_id" => "e1" } },
       { service: "core", name: "db transaction", from: 1.0, to: 2.0, facts: {} }]
    )
  end

  it "takes the same report twice as one" do
    trip = set_off
    2.times { trips.report(sent(trip.id, "db transaction")) }
    expect(trip.spans.size).to eq(1)
  end

  it "asks for a trace that every service keeps" do
    expect(set_off.ticket[:traceparent]).to match(/\A00-\h{32}-\h{16}-01\z/)
  end

  it "gives a visitor a few, then asks them to wait, and the next visitor their own" do
    6.times { expect(set_off).to be_a(Jwallet::Demo::Trip) }
    expect(set_off).to match(["visitor", be_between(1, 20)])
    expect(set_off(visitor: "b")).to be_a(Jwallet::Demo::Trip)
  end

  it "shows newcomers the latest that has arrived everywhere, and no more than twenty are kept" do
    expect(trips.look).to be_nil
    first = set_off
    expect(trips.look).to be_nil
    allow(first).to receive(:arrived?).and_return(true)
    expect(trips.look).to be(first)
    20.times { |i| set_off(visitor: i.to_s) }
    expect(trips.look(id: first.id)).to be_nil
  end

  it "stops waiting for a part that never answers" do
    now = Time.at(1_000)
    trip = Jwallet::Demo::Trip.new(way: "card", order_id: "o", clock: -> { now })
    trip.look_again(db)
    expect(trip).not_to be_over
    now += 13
    trip.look_again(db)
    expect(trip).to be_over
  end
end
