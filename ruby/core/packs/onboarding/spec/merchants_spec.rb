# frozen_string_literal: true

RSpec.describe Merchants, :db do
  it "creates a merchant once per key" do
    key = SecureRandom.uuid
    first = described_class.create(db, actor: "spec", key:, name: "Shop", fee_bps: 290)
    expect(described_class.create(db, actor: "spec", key:, name: "Shop", fee_bps: 290)).to eq(first)
    expect(described_class.find!(db, first["merchant_id"])).to include(name: "Shop", fee_bps: 290, status: "ACTIVE")
  end

  it "validates the name and fee" do
    expect { described_class.create(db, actor: "spec", key: "k", name: " ", fee_bps: 0) }.to raise_error(Merchants::InvalidRequest)
    expect { described_class.create(db, actor: "spec", key: "k", name: "Shop", fee_bps: 10_001) }.to raise_error(Merchants::InvalidRequest)
  end
end
