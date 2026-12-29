# frozen_string_literal: true

RSpec.describe Deals, :db do
  let(:merchant) { new_merchant }

  def offer(price = 5_000, value = 5_500, key: SecureRandom.uuid, shop: merchant)
    described_class.create(db, actor: "spec", key:, merchant_id: shop, currency: "USD", price:, value:)
  end

  def on_offer(shop = merchant) = described_class.on_offer(db, merchant_id: shop, currency: "USD").map { it[:price] }
  def refused(code) = raise_error(described_class::Refused) { expect(it.code).to eq(code) }

  it "is offered once per key, cheapest first, until the shop stops it" do
    offer(10_000, 11_500)
    made = offer(5_000, 5_500, key: "once-#{merchant}")
    expect(offer(5_000, 5_500, key: "once-#{merchant}")[:id]).to eq(made[:id])
    expect(on_offer).to eq([5_000, 10_000])
    2.times { described_class.stop(db, merchant_id: merchant, id: made[:id]) }
    expect(on_offer).to eq([10_000])
    expect(described_class.list(db, merchant_id: merchant).map { it[:status] }).to eq(%w[ACTIVE STOPPED])
  end

  it "belongs to one shop" do
    made = offer
    expect(on_offer(new_merchant)).to be_empty
    expect { described_class.stop(db, merchant_id: new_merchant, id: made[:id]) }.to raise_error(described_class::NotFound)
  end

  it "must be worth buying, and not a slip of the finger" do
    [[5_000, 5_000], [5_000, 7_501], [499, 600], [50_001, 55_000]].each do |price, value|
      expect { offer(price, value) }.to raise_error(described_class::InvalidRequest)
    end
    expect(offer(5_000, 7_500)).to include(price: 5_000, value: 7_500)
  end

  it "leaves a customer with few to choose from, also when two people add one at once" do
    3.times { offer(1_000 + it, 1_200) }
    add = lambda do |i|
      offer(2_000 + i, 2_500) && :made
    rescue described_class::Refused => e
      e.code
    end
    outcomes = Array.new(4) { |i| Thread.new { add.call(i) } }.map(&:value)
    expect(outcomes.count(:made)).to eq(1)
    expect(outcomes - [:made]).to all(eq("deal_too_many"))
    expect(on_offer.size).to eq(4)
  end
end
