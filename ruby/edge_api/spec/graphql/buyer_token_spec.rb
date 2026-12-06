# frozen_string_literal: true

require "rails_helper"

RSpec.describe BuyerToken do
  subject(:tokens) { described_class.new("s" * 32) }

  it "round-trips a buyer id" do
    expect(tokens.verify(tokens.issue("abc"))).to eq("abc")
  end

  it "rejects a token signed with another secret" do
    expect(tokens.verify(described_class.new("t" * 32).issue("abc"))).to be_nil
  end

  it "rejects a missing token" do
    expect(tokens.verify("")).to be_nil
    expect(tokens.verify(nil)).to be_nil
  end
end
