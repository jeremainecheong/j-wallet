# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::Demo::Paydays do
  let(:script) { Jwallet::Demo::Script.new(ends_at: Time.utc(2026, 12, 30, 9), days: 180) }
  let(:world) { double(shops: Jwallet::Demo::Catalog::SHOPS.to_h { [it.slug, {}] }) }
  let(:paydays) { described_class.new(nil, double(world:), script) }

  def shop(slug) = Jwallet::Demo::Catalog.shop(slug)
  def days(slug) = (0..180).select { |day| paydays.due?(shop(slug), day) }

  it "pays most shops weekly, never within two days of the visit" do
    paid = days("fern-and-field")
    expect(paid.each_cons(2).map { |a, b| b - a }.uniq).to eq([7])
    expect(180 - paid.last).to be_between(2, 5)
  end

  it "follows each shop's own schedule" do
    expect(days("marrow-street-bakery").size).to eq(181)
    expect(days("ash-and-comb").size).to be_between(5, 6)
    expect(days("velvet-anchor")).to be_empty
  end

  it "has people asking for money on their own days, one of them turned down" do
    asked = (0..180).flat_map { |day| paydays.asks(day) }
    expect(asked.map { |shop, _| shop.slug }.uniq).to contain_exactly("fern-and-field", "velvet-anchor")
    expect(asked.count { |_, ask| ask.refused }).to eq(1)
  end

  it "gives every shop a bank, and one that takes no instant payouts" do
    banks = Jwallet::Demo::Catalog::SHOPS.map { described_class.bank(it) }
    expect(banks.map { it[:last4] }).to all(match(/\A\d{4}\z/))
    expect(banks.count { !it[:instant] }).to eq(1)
  end
end
