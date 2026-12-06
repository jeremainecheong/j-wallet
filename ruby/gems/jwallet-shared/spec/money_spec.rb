# frozen_string_literal: true

require "jwallet/shared/money"

RSpec.describe Jwallet::Shared::Money do
  let(:usd) { ->(n) { described_class.new(amount_minor: n, currency: "USD") } }

  it "adds and subtracts in minor units" do
    expect(usd[8000] + usd[2000]).to eq(usd[10_000])
    expect(usd[10_000] - usd[8000]).to eq(usd[2000])
  end

  it "rejects floats" do
    expect { described_class.new(amount_minor: 80.0, currency: "USD") }.to raise_error(ArgumentError)
  end

  it "refuses to mix currencies" do
    expect do
      usd[100] + described_class.new(amount_minor: 100, currency: "SGD")
    end.to raise_error(ArgumentError, /currency mismatch/)
  end

  it "formats for humans" do
    expect(usd[9700].to_s).to eq("USD 97.00")
  end
end
