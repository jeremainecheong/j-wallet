# frozen_string_literal: true

require_relative "spec_helper"
require "sequel"

RSpec.describe Jwallet::StripeBridge::EventStore do
  let(:db) { Sequel.connect("mock://postgres") }
  let(:store) { described_class.new(db) }
  let(:stored) do
    Jwallet::StripeBridge::StoredEvent.new(stripe_event_id: "evt_1", type: "charge.succeeded",
                                           stripe_object_id: "ch_1", account: nil, object: {})
  end

  it "inserts once by Stripe event id" do
    db.fetch = [{ stripe_event_id: "evt_1" }]
    expect(store.record(stored, payload: "{}")).to be(true)
    expect(db.sqls.last).to include("ON CONFLICT (\"stripe_event_id\") DO NOTHING", "RETURNING \"stripe_event_id\"")

    db.fetch = []
    expect(store.record(stored, payload: "{}")).to be(false)
  end

  it "reads back unapplied events as workflow input" do
    payload = JSON.generate(id: "evt_7", type: "payout.paid", account: "acct_1",
                            data: { object: { id: "po_1", metadata: {} } })
    db.fetch = [{ stripe_event_id: "evt_7", type: "payout.paid", payload: }]
    events = store.unapplied(older_than: 300)
    expect(events.map(&:to_input)).to eq([{ "stripe_event_id" => "evt_7", "type" => "payout.paid",
                                            "object_id" => "po_1", "account" => "acct_1",
                                            "object" => { "id" => "po_1", "metadata" => {} } }])
    expect(db.sqls.last).to include("\"applied_at\" IS NULL", "now() - '300 seconds'::INTERVAL")
  end
end
