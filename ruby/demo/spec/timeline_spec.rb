# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Timeline do
  let(:walls) { (1..).lazy.map { "2026-12-29 01:00:00.#{it.to_s.rjust(6, '0')}+00" }.each_entry }
  let(:db) { instance_double(Sequel::Database).tap { |db| allow(db).to receive(:get) { walls.next } } }
  let(:june) { Time.utc(2026, 6, 1, 9) }

  before { [described_class.drain, described_class.drain_events] }

  it "notes which moment each transaction stands for, in order" do
    described_class.at(june) { 2.times { described_class.note(db) } }
    notes = described_class.drain
    expect(notes.map(&:first)).to eq(["2026-12-29 01:00:00.000001+00", "2026-12-29 01:00:00.000002+00"])
    expect(notes.map(&:last)).to match([be > june, be > notes.first.last])
    expect(described_class.drain).to be_empty
  end

  it "notes nothing when life goes on as normal" do
    described_class.note(db)
    expect(described_class.drain).to be_empty
    expect(described_class.moment).to be_nil
  end

  it "returns to the moment before, whatever happened inside" do
    described_class.at(june) do
      expect { described_class.at(june + 60) { raise "no" } }.to raise_error("no")
      expect(described_class.moment).to eq(june)
    end
  end

  it "begins a transaction again when another one began in the same microsecond" do
    shared = Module.new { def self.transaction(database, **) = yield(database) }
    shared.singleton_class.prepend(described_class::Hook)
    allow(db).to receive(:get).and_return("one", "one", "two", "one")
    written = []

    described_class.at(june) { shared.transaction(db) { written << :clocked_in } }
    described_class.at(june + 3600) { shared.transaction(db) { written << :clocked_out } }

    expect(written).to eq(%i[clocked_in clocked_out])
    expect(described_class.drain).to match([["one", be_between(june, june + 5)], ["two", be_between(june + 3600, june + 3605)]])
    described_class.at(june) { described_class.note(db) } # a new story may use it again
    expect(described_class.drain.map(&:first)).to eq(["one"])
  end

  it "dates events by the story and leaves live ones to the database" do
    outbox = Module.new do
      def self.append(**) = row(**)
      def self.row(**facts) = facts
      private_class_method :row
    end
    outbox.singleton_class.prepend(described_class::EventHook)
    facts = { topic: "orders", event_type: "order.completed", payload: { id: 1 } }

    expect(outbox.append(**facts)).not_to include(:created_at)
    expect(described_class.at(june) { outbox.append(**facts) }).to include(created_at: june)
    expect(described_class.drain_events).to contain_exactly(
      include("event_type" => "order.completed", "created_at" => june, "payload" => { "id" => 1 })
    )
  end

  it "forgets the events of a transaction that did not go through, and of its earlier attempts" do
    shared = Module.new do
      def self.transaction(database, **)
        yield database
        yield database
      end
    end
    shared.singleton_class.prepend(described_class::Hook)
    write = ->(id) { described_class.note_event({}, payload: { id: }, event_type: "order.completed") }
    seen = -> { described_class.drain_events.map { it["payload"]["id"] } }

    expect { shared.transaction(db) { write.call(1) && raise("undone") } }.to raise_error("undone")
    expect(seen.call).to be_empty
    shared.transaction(db) { write.call(2) }
    write.call(3)
    expect(seen.call).to eq([2, 3])
  end
end
