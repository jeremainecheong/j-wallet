# frozen_string_literal: true

RSpec.describe Jwallet::Demo::Burst::People do
  it "settles up in fewer payments than there are people" do
    balances = [150, 90, 100, 60, 130, 70]
    payments = described_class.settling(balances, level: 100)
    payments.each do |from, to, amount|
      balances[from] -= amount
      balances[to] += amount
    end
    expect(balances).to eq([100] * 6)
    expect(payments.size).to be < 6
    expect(described_class.settling([100, 100], level: 100)).to be_empty
  end
end
