# frozen_string_literal: true

RSpec.describe Jwallet::Demo::TokenBucket do
  let(:time) { [0.0] }
  let(:bucket) { described_class.new(holds: 2, every: 30, clock: -> { time.first }) }

  it "allows a few at once, then one each time a token comes back" do
    expect(Array.new(3) { bucket.take("a") }).to eq([0, 0, 30])
    expect(bucket.take("b")).to eq(0)
    time[0] = 30.0
    expect(Array.new(2) { bucket.take("a") }).to eq([0, 30])
  end

  it "forgets visitors who have been gone for a while" do
    50.times { bucket.take(it) }
    time[0] = 100.0
    bucket.take("new")
    expect(bucket.size).to eq(1)
  end
end
