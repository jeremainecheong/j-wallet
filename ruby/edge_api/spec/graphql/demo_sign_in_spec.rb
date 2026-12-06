# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::DemoSignIn do
  include BuyerGraphqlHelpers

  let(:mutation) { "mutation($input: DemoSignInInput!) { demoSignIn(input: $input) { token viewer { id } } }" }

  it "issues a token for a new buyer" do
    payload = run_graphql(mutation, variables: { "input" => {} }, buyer_id: nil, demo_sign_in: true).dig("data", "demoSignIn")

    expect(tokens.verify(payload["token"])).to eq(payload.dig("viewer", "id"))
  end

  it "reuses a given buyer id" do
    input = { "buyerId" => BuyerGraphqlHelpers::BUYER_ID.upcase }
    payload = run_graphql(mutation, variables: { "input" => input }, buyer_id: nil, demo_sign_in: true).dig("data", "demoSignIn")

    expect(payload.dig("viewer", "id")).to eq(BuyerGraphqlHelpers::BUYER_ID)
  end

  it "rejects a buyer id that is not a UUID" do
    result = run_graphql(mutation, variables: { "input" => { "buyerId" => "bob" } }, buyer_id: nil, demo_sign_in: true)

    expect(result["errors"].map { |e| e.dig("extensions", "code") }).to eq(["INVALID"])
  end

  it "is off unless the server enables it" do
    result = run_graphql(mutation, variables: { "input" => {} }, buyer_id: nil)

    expect(result["errors"].map { |e| e.dig("extensions", "code") }).to eq(["FORBIDDEN"])
  end
end
