# frozen_string_literal: true

RSpec.describe Orders, :db do
  let(:merchant) { new_merchant }

  def create(key: SecureRandom.uuid, amount: 2_000, merchant_id: merchant, intent: "CAPTURE")
    described_class.create(db, actor: "spec", key:, merchant_id:, intent:, amount: usd(amount), merchant_reference: "ref-1")
  end

  it "creates a CREATED order once per key" do
    key = SecureRandom.uuid
    order = create(key:)
    expect(order).to include("status" => "CREATED", "amount_minor" => 2_000, "currency" => "USD", "merchant_reference" => "ref-1")
    expect(create(key:)).to eq(order)
  end

  it "rejects bad intents, non-positive amounts and unknown or suspended merchants" do
    expect { create(intent: "SALE") }.to raise_error(Orders::InvalidRequest)
    expect { create(amount: 0) }.to raise_error(Orders::InvalidRequest)
    expect { create(merchant_id: SecureRandom.uuid) }.to raise_error(Merchants::NotFound)
    db[Merchants::TABLE].where(id: merchant).update(status: "SUSPENDED")
    expect { create }.to raise_error(Merchants::InvalidRequest)
  end
end
