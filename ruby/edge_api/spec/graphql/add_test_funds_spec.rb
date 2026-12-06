# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::AddTestFunds do
  include BuyerGraphqlHelpers

  let(:mutation) do
    <<~GRAPHQL
      mutation($input: AddTestFundsInput!) {
        addTestFunds(input: $input) { wallet { available { amountMinor } } errors { code message } }
      }
    GRAPHQL
  end

  def add(amount: "5000", key: "fund-1", **)
    run_graphql(mutation, variables: { "input" => { "amountMinor" => amount, "idempotencyKey" => key } }, **)
  end

  before { stub_wallet(balance: 5_000) }

  it "credits the buyer's wallet with the buyer's idempotency key" do
    funded = having_attributes(wallet_id: BuyerGraphqlHelpers::WALLET_ID, amount: usd(5_000),
                               idempotency: having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "fund-1"))
    allow(wallet_stub).to receive(:fund_for_test).with(funded, anything).and_return(PB::FundForTestResponse.new(journal_id: "j"))
    expect(add.dig("data", "addTestFunds")).to eq("wallet" => { "available" => { "amountMinor" => "5000" } }, "errors" => [])
  end

  it "refuses zero, negative and over-limit amounts without calling core" do
    %w[0 -5 1000001].each do |amount|
      expect(add(amount:).dig("data", "addTestFunds", "errors", 0, "code")).to eq("INVALID")
    end
  end

  it "says so when the server has test funding turned off" do
    allow(wallet_stub).to receive(:fund_for_test).and_raise(GRPC::PermissionDenied.new("disabled"))
    expect(add.dig("data", "addTestFunds", "errors", 0, "code")).to eq("NOT_ALLOWED")
  end

  it "asks for a retry with the same key when the outcome is unknown" do
    allow(wallet_stub).to receive(:fund_for_test).and_raise(GRPC::Unavailable.new("down"))
    expect(add.dig("data", "addTestFunds", "errors", 0, "code")).to eq("RETRY")
  end

  it "requires sign-in" do
    expect(add(buyer_id: nil)["errors"].first.dig("extensions", "code")).to eq("UNAUTHENTICATED")
  end
end
