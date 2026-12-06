# frozen_string_literal: true

RSpec.describe Jwallet::WebhookDispatcher::Event do
  let(:merchant_id) { "5b6c2b6e-6f0e-4d4e-9a57-0d7f1c1e2a3b" }
  let(:row) do
    { "event_id" => "0f5c7a52-1b7e-4a39-8c0e-6d1b2c3d4e5f", "event_type" => "payment.succeeded", "schema_version" => 1,
      "partition_key" => "order-1", "payload" => { "merchant_id" => merchant_id, "amount_minor" => 1000 },
      "created_at" => "2026-12-06T09:00:00Z" }
  end

  it "parses a bare CDC query message and a wrapped changefeed message" do
    [JSON.generate(row), JSON.generate("after" => row)].each do |raw|
      event = described_class.parse(raw)
      expect(event.event_id).to eq(row["event_id"])
      expect(event.merchant_id).to eq(merchant_id)
    end
  end

  it "ignores empty messages and deletes" do
    expect(described_class.parse(nil)).to be_nil
    expect(described_class.parse(JSON.generate("after" => nil))).to be_nil
  end

  it "has no merchant when the payload does not name a valid one" do
    expect(described_class.from_row(row.merge("payload" => { "wallet_id" => "x" })).merchant_id).to be_nil
    expect(described_class.from_row(row.merge("payload" => { "merchant_id" => "nope" })).merchant_id).to be_nil
  end

  it "builds the merchant-facing body with the event id as its id" do
    body = JSON.parse(described_class.from_row(row).to_body)
    expect(body).to include("id" => row["event_id"], "object" => "event", "type" => "payment.succeeded",
                            "created" => Time.utc(2026, 12, 6, 9).to_i, "data" => row["payload"])
  end
end
