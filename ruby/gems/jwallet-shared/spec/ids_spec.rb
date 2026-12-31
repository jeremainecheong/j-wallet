# frozen_string_literal: true

require "jwallet/shared/ids"

RSpec.describe Jwallet::Shared::Ids do
  let(:ids) { Array.new(2_000) { described_class.fresh } }

  it "makes UUIDs of version 8, no two the same" do
    expect(ids).to all(match(/\A\h{8}-\h{4}-8\h{3}-[89ab]\h{3}-\h{12}\z/))
    expect(ids.uniq.size).to eq(ids.size)
  end

  it "puts ids made at about the same time in sixteen places" do
    expect(ids.map { it[0] }.uniq.size).to eq(16)
    expect(ids.map { it[1, 6] }.uniq.size).to be <= 2
  end

  it "says when it was made" do
    time = described_class.fresh.delete("-")[1, 11].to_i(16) / 1000.0

    expect(time).to be_within(5).of(Time.now.to_f)
  end
end
