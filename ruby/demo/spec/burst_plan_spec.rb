# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Burst::Plan do
  it "never has anybody pay themselves" do
    described_class::TROUBLES.each do |trouble|
      plan = described_class.draw(500, trouble)
      expect(plan.size).to eq(500)
      expect(plan).to all(satisfy { it.from != it.to && it.amount.positive? })
    end
  end

  it "sends everybody to one person in a rush, and loses answers only when asked" do
    expect(described_class.draw(100, "rush").map(&:to).uniq.size).to eq(1)
    expect(described_class.draw(500, "none").sum(&:lost)).to eq(0)
    expect(described_class.draw(500, "lost").count { it.lost.positive? }).to be_between(75, 175)
  end
end
