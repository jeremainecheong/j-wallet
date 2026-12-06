# frozen_string_literal: true

RSpec.describe Jwallet::WebhookDispatcher::RetryPolicy do
  subject(:policy) { described_class.new(max_attempts: 5, base_delay: 60.0, max_delay: 600.0) }

  it "doubles the delay with at least half of it kept after jitter, up to the cap" do
    low = Struct.new(:rand).new(0.0)
    high = Struct.new(:rand).new(1.0)
    expect([1, 2, 3, 4, 5].map { |n| policy.delay_after(n, random: high) }).to eq([60.0, 120.0, 240.0, 480.0, 600.0])
    expect(policy.delay_after(1, random: low)).to eq(30.0)
  end

  it "is exhausted after max_attempts" do
    expect(policy.exhausted?(4)).to be(false)
    expect(policy.exhausted?(5)).to be(true)
  end

  it "retries for about 3 days by default" do
    policy = described_class.new
    worst = Struct.new(:rand).new(1.0)
    total = (1...policy.max_attempts).sum { |n| policy.delay_after(n, random: worst) }
    expect(total / 86_400).to be_within(0.2).of(2.85)
  end
end
