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

  describe "API keys" do
    let(:merchant_id) { new_merchant }

    it "authenticates a new key's secret and stores only its hash" do
      key = described_class.create_api_key(db, merchant_id:)

      expect(key["secret"]).to start_with("sk_test_")
      expect(described_class.authenticate(db,
                                          secret: key["secret"])).to include("merchant_id" => merchant_id, "mode" => "TEST",
                                                                             "api_key_id" => key["api_key_id"])
      row = db[Merchants::API_KEYS].where(id: key["api_key_id"]).first
      expect(row.values.map(&:to_s)).not_to include(key["secret"])
      expect(key["secret"]).to start_with(row[:prefix])
    end

    it "rejects unknown and revoked secrets and keys of suspended merchants" do
      key = described_class.create_api_key(db, merchant_id:)
      expect { described_class.authenticate(db, secret: "sk_test_nope") }.to raise_error(Merchants::Unauthenticated)
      expect { described_class.authenticate(db, secret: nil) }.to raise_error(Merchants::Unauthenticated)

      db[Merchants::TABLE].where(id: merchant_id).update(status: "SUSPENDED")
      expect { described_class.authenticate(db, secret: key["secret"]) }.to raise_error(Merchants::Unauthenticated)
      db[Merchants::TABLE].where(id: merchant_id).update(status: "ACTIVE")

      2.times { described_class.revoke_api_key(db, merchant_id:, api_key_id: key["api_key_id"]) }
      expect { described_class.authenticate(db, secret: key["secret"]) }.to raise_error(Merchants::Unauthenticated)
    end

    it "only lets a merchant revoke its own keys" do
      key = described_class.create_api_key(db, merchant_id:)
      expect { described_class.revoke_api_key(db, merchant_id: new_merchant, api_key_id: key["api_key_id"]) }.to raise_error(Merchants::NotFound)
    end
  end
end
