# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::SignOutEverywhere do
  include BuyerGraphqlHelpers

  let(:mutation) { "mutation { signOutEverywhere(input: {}) { signedOut errors { code } } }" }

  it "records the sign-out in core and drops the cached session time" do
    account = BuyerGraphqlHelpers::V1::BuyerAccount.new(buyer_id: BuyerGraphqlHelpers::BUYER_ID, sessions_valid_after_unix_ms: 1)
    allow(buyers_stub).to receive(:sign_out_everywhere).with(having_attributes(buyer_id: BuyerGraphqlHelpers::BUYER_ID), anything)
                                                       .and_return(BuyerGraphqlHelpers::V1::GetBuyerAccountResponse.new(account:))
    Rails.cache.write(BuyerSessions.key(BuyerGraphqlHelpers::BUYER_ID), 0)

    payload = run_graphql(mutation).dig("data", "signOutEverywhere")

    expect(payload).to eq("signedOut" => true, "errors" => [])
    expect(Rails.cache.read(BuyerSessions.key(BuyerGraphqlHelpers::BUYER_ID))).to be_nil
  end

  it "refuses sandbox buyers, who have no account" do
    allow(buyers_stub).to receive(:sign_out_everywhere).and_raise(GRPC::NotFound)

    payload = run_graphql(mutation).dig("data", "signOutEverywhere")

    expect(payload).to eq("signedOut" => false, "errors" => [{ "code" => "NOT_ALLOWED" }])
  end

  it "needs a signed-in buyer" do
    result = run_graphql(mutation, buyer_id: nil)

    expect(result["errors"].map { |e| e.dig("extensions", "code") }).to eq(["UNAUTHENTICATED"])
  end
end
