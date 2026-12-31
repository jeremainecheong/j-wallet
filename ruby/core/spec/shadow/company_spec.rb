# frozen_string_literal: true

require "jwallet/shadow"

RSpec.describe Jwallet::Shadow::Company do
  let(:company) { described_class.new }

  it "knows who belongs to an order from the calls that made and paid it" do
    expect(company.of(%w[shop], %w[order], reads: false)).to match_array(%w[shop order])
    company.of(%w[order wallet], %w[payment], reads: false, about: %w[order])
    expect(company.of(%w[order], %w[refund], reads: false, about: %w[order])).to match_array(%w[order shop wallet payment refund])
  end

  it "takes a read at its word" do
    company.of(%w[order wallet], [], reads: false)
    expect(company.of(%w[order], [], reads: true)).to eq(%w[order])
    expect(company.of(%w[shop], %w[wallet], reads: true)).to eq(%w[shop wallet])
  end

  it "names nobody for a change to something from before the tape, or to nothing in particular" do
    2.times { |i| expect(company.of(%w[old], ["refund#{i}"], reads: false, about: %w[old])).to be_empty }
    expect(company.of([], %w[shop], reads: false)).to be_empty
  end

  it "does not tie everybody together through a shop that all of them use" do
    30.times { |i| company.of(["shop", "wallet#{i}"], ["order#{i}"], reads: false) }
    expect(company.of(%w[shop mine], %w[new], reads: false)).to eq(%w[shop mine new])
    expect(company.of(%w[order3], [], reads: false, about: %w[order3])).to match_array(%w[order3 shop wallet3])
  end

  it "names nobody once so much belongs to an order that some was forgotten" do
    company.of(%w[wallet], %w[order], reads: false)
    25.times { |i| company.of(%w[order], ["refund#{i}"], reads: false, about: %w[order]) }
    expect(company.of(%w[order], [], reads: false, about: %w[order])).to be_empty
  end

  it "knows that a wallet and its owner are the same person" do
    company.owns("ada", "wallet")
    expect(company.of(%w[wallet], %w[order], reads: false)).to eq(%w[ada order])
    expect(company.of(%w[ada], [], reads: true)).to eq(%w[ada])
  end
end
