# frozen_string_literal: true

RSpec.describe Payments do
  let(:flat) { { fee_bps: 290, fee_fixed: 0, wallet_fee_bps: nil, wallet_fee_fixed: nil } }
  let(:plan) { { fee_bps: 310, fee_fixed: 30, wallet_fee_bps: 100, wallet_fee_fixed: 0 } }

  it "charges a share rounded half up plus the fixed part, by method" do
    expect(described_class.fee_for(4_000, flat, method: "CARD")).to eq(116)
    expect(described_class.fee_for(4_000, flat, method: "WALLET")).to eq(116)
    expect(described_class.fee_for(1_250, flat, method: "CARD")).to eq(36) # 36.25
    expect(described_class.fee_for(50, flat, method: "CARD")).to eq(1) # 1.45
    expect(described_class.fee_for(1_000, flat.merge(fee_bps: 0), method: "CARD")).to eq(0)
    expect(described_class.fee_for(10_000, plan, method: "CARD")).to eq(340)
    expect(described_class.fee_for(10_000, plan, method: "WALLET")).to eq(100)
  end

  it "never charges more than the payment" do
    expect(described_class.fee_for(10, plan, method: "CARD")).to eq(10)
  end

  it "costs the same however an order is split when both methods share a rate" do
    (1..60).each do |card|
      fees = described_class.split_fees(card_amount: card, wallet_amount: 61 - card, merchant: flat)
      expect(fees.values.sum).to eq(described_class.fee_for(61, flat, method: "CARD"))
    end
  end

  it "charges each leg of a split order its own rate and the fixed part once" do
    expect(described_class.split_fees(card_amount: 4_000, wallet_amount: 6_000, merchant: plan)).to eq(card: 154, wallet: 60)
    expect(described_class.split_fees(card_amount: 0, wallet_amount: 6_000, merchant: plan)).to eq(card: 0, wallet: 60)
  end
end
