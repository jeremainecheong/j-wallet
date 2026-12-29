# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Timeline do
  let(:db) { instance_double(Sequel::Database, get: "2026-12-29 01:00:00+00") }
  let(:june) { Time.utc(2026, 6, 1, 9) }

  before { [described_class.drain, described_class.drain_events] }

  it "notes which moment each transaction stands for, in order" do
    described_class.at(june) { 2.times { described_class.note(db) } }
    notes = described_class.drain
    expect(notes.map(&:first)).to all(eq("2026-12-29 01:00:00+00"))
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
