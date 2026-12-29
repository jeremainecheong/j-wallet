# frozen_string_literal: true

require "jwallet/shared"
require_relative "spec_helper"

# Runs against a real CockroachDB with migrations applied (CI sets DATABASE_URL).
RSpec.describe Jwallet::StripeBridge::EventStore, :db do
  let(:db) { Jwallet::Shared::Db.connect }
  let(:store) { described_class.new(db) }
  let(:table) { db[Sequel[:integration][:stripe_events]] }
  let(:event_id) { "evt_#{SecureRandom.hex(8)}" }
  let(:payload) do
    JSON.generate(id: event_id, type: "payment_intent.succeeded", account: nil,
                  data: { object: { id: "pi_1", metadata: { jwallet_attempt_id: "att-1" } } })
  end
  let(:stored) do
    Jwallet::StripeBridge::StoredEvent.from_row(stripe_event_id: event_id, type: "payment_intent.succeeded", payload:)
  end

  after { db.disconnect }

  it "stores an event once and reports the duplicate" do
    expect(store.record(stored, payload:)).to be(true)
    expect(store.record(stored, payload:)).to be(false)
    row = table.where(stripe_event_id: event_id).first
    expect(row).to include(type: "payment_intent.succeeded", object_id: "pi_1", applied_at: nil)
  end

  it "lists only old unapplied events, as workflow input" do
    store.record(stored, payload:)
    expect(store.unapplied(older_than: 3600).map(&:stripe_event_id)).not_to include(event_id)

    table.where(stripe_event_id: event_id).update(received_at: Sequel.lit("now() - INTERVAL '2 hours'"))
    found = store.unapplied(older_than: 3600, limit: 1000).find { |e| e.stripe_event_id == event_id }
    expect(found.to_input).to include("object_id" => "pi_1", "type" => "payment_intent.succeeded")

    table.where(stripe_event_id: event_id).update(applied_at: Sequel::CURRENT_TIMESTAMP)
    expect(store.unapplied(older_than: 3600, limit: 1000).map(&:stripe_event_id)).not_to include(event_id)
  end

  it "tries an event that keeps failing less and less often, and after the others" do
    old = Sequel.lit("now() - INTERVAL '3 hours'")
    store.record(stored, payload:)
    table.where(stripe_event_id: event_id).update(received_at: old)
    due = -> { store.unapplied(older_than: 3600, limit: 10_000).map(&:stripe_event_id) }

    waits = Array.new(12) do
      store.dispatched(event_id)
      table.where(stripe_event_id: event_id).get(Sequel.lit("round(extract(epoch from next_dispatch_at - now()) / 60)::INT"))
    end
    expect(waits.first(4)).to eq([1, 2, 4, 8])
    expect(waits.last).to eq(360)
    expect(due.call).not_to include(event_id)

    fresh_id = "evt_fresh_#{SecureRandom.hex(4)}"
    table.insert(stripe_event_id: fresh_id, type: "payout.paid", object_id: "", payload: Sequel.cast("{}", :jsonb),
                 received_at: Sequel.lit("now() - INTERVAL '2 hours'"))
    table.where(stripe_event_id: event_id).update(next_dispatch_at: old)
    expect(due.call.index(fresh_id)).to be < due.call.index(event_id)
  end

  it "still lists an event whose stored payload is malformed, from its columns" do
    bad_id = "evt_bad_#{SecureRandom.hex(4)}"
    table.insert(stripe_event_id: bad_id, type: "payout.paid", object_id: "", payload: Sequel.cast("{}", :jsonb),
                 received_at: Sequel.lit("now() - INTERVAL '2 hours'"))

    found = store.unapplied(older_than: 3600, limit: 1000).find { |e| e.stripe_event_id == bad_id }

    expect(found.to_input).to include("type" => "payout.paid", "object_id" => "", "object" => {})
  end
end
