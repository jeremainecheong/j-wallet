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
    zzz = Jwallet::Shared::Money.new(amount_minor: 100, currency: "ZZZ")
    expect do
      described_class.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, intent: "CAPTURE", amount: zzz)
    end
      .to raise_error(Orders::InvalidRequest, /not supported/)
    expect { create(merchant_id: SecureRandom.uuid) }.to raise_error(Merchants::NotFound)
    db[Merchants::TABLE].where(id: merchant).update(status: "SUSPENDED")
    expect { create }.to raise_error(Merchants::InvalidRequest)
  end

  describe ".list" do
    it "pages through one merchant's orders newest first" do
      ids = Array.new(5) { new_order(merchant, 100) }
      new_order(new_merchant, 100) # another merchant's order never shows up

      first, more = described_class.list(db, merchant_id: merchant, limit: 3)
      expect(more).to be(true)
      second, more = described_class.list(db, merchant_id: merchant, limit: 3, starting_after: first.last[:id])
      expect(more).to be(false)
      expect((first + second).map { it[:id] }).to eq(ids.reverse)
    end

    it "rejects bad limits and another merchant's cursor" do
      expect { described_class.list(db, merchant_id: merchant, limit: 101) }.to raise_error(Orders::InvalidRequest)
      other = new_order(new_merchant, 100)
      expect { described_class.list(db, merchant_id: merchant, starting_after: other) }.to raise_error(Orders::InvalidRequest)
    end
  end
end
