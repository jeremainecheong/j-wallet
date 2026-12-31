# frozen_string_literal: true

RSpec.describe Jwallet::WebhookDispatcher::StartingPoint do
  subject(:start) { described_class.new(clock: -> { times.first }) }

  let(:at) { Time.utc(2027, 1, 1, 12) }
  let(:times) { [100.0] }

  it "starts at the front, then a little before the last delivery it found" do
    expect(start.for([])).to be_nil
    start.found([], [at, at + 5])
    expect(start.for([])).to eq(at + 4)
  end

  it "stays where it is when nothing was found" do
    start.for([])
    start.found([], [at])
    start.found([], [])
    expect(start.for([])).to eq(at - 1)
  end

  it "looks from the front again after a while, for what appeared behind it" do
    start.for([])
    start.found([], [at])
    times.unshift(100.0 + described_class::LOOK_BACK)
    expect(start.for([])).to be_nil
  end

  it "does not skip an endpoint that was passed over once it no longer is" do
    start.for([])
    start.found([], [at])
    start.found(%w[busy], [at + 60])

    expect(start.for(%w[busy])).to eq(at + 59)
    expect(start.for(%w[busy other])).to eq(at + 59)
    expect(start.for([])).to eq(at - 1)
    expect(start.for(%w[other])).to eq(at - 1)
  end
end
