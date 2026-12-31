# frozen_string_literal: true

require "jwallet/shared"

RSpec.describe Jwallet::Shared::Outbox do
  let(:db) { Sequel.mock(host: "postgres") }
  let(:id) { "5f1d3a52-6c0b-4c57-9a43-0b7f3c1e2d10" }
  let(:event) do
    { topic: "jwallet.payments.v1", partition_key: id, event_type: "store_order.ready", payload: { store_order_id: id } }
  end
  let(:wrong) { event.merge(payload: { store_order_id: id, colour: "red" }) }
  let(:mode) { nil }

  around do |example|
    before = ENV.fetch("EVENT_SHAPES", nil)
    ENV["EVENT_SHAPES"] = mode
    example.run
  ensure
    ENV["EVENT_SHAPES"] = before
    described_class.on_held = nil
  end

  it "writes an event that fits under its topic" do
    expect(described_class.insert_sql(db, **event)).to include("'jwallet.payments.v1'")
    expect(described_class.insert_all_sql(db, [event])).not_to include("held:")
  end

  it "holds one that does not, lets its transaction go on, and tells" do
    told = []
    described_class.on_held = ->(**about) { told << about }

    expect(described_class.insert_sql(db, **wrong)).to include("'held:jwallet.payments.v1'")
    expect(told).to eq([{ topic: "jwallet.payments.v1", event_type: "store_order.ready",
                          problems: ["colour is not in the schema"] }])
  end

  it "holds only the wrong ones of many" do
    sql = described_class.insert_all_sql(db, [event, wrong, event])

    expect([sql.scan("held:jwallet").size, sql.scan("jwallet.payments.v1").size]).to eq([1, 3])
  end

  context "when strict" do
    let(:mode) { "strict" }

    it "raises" do
      expect { described_class.insert_sql(db, **wrong) }.to raise_error(described_class::Misfit, /colour is not in the schema/)
    end
  end
end
