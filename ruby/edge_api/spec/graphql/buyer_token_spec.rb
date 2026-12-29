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

  it "records when the token was issued" do
    now = Time.at(1_800_000_000.1234)

    expect(tokens.session(tokens.issue("abc", now:))).to eq(BuyerToken::Session.new("abc", 1_800_000_000_123, false))
  end

  it "reads tokens issued before issue times were recorded as issued at 0" do
    verifier = ActiveSupport::MessageVerifier.new("s" * 32, digest: "SHA256", serializer: JSON)
    legacy = verifier.generate("abc", purpose: BuyerToken::PURPOSE, expires_in: 60)

    expect(tokens.session(legacy)).to eq(BuyerToken::Session.new("abc", 0, false))
  end

  it "rejects a missing token" do
    expect(tokens.verify("")).to be_nil
    expect(tokens.verify(nil)).to be_nil
  end
end
