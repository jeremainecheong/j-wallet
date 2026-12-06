# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Types::BuyerType do
  include BuyerGraphqlHelpers

  describe "#wallet" do
    let(:query) do
      "query($currency: String) { viewer { id wallet(currency: $currency) { id currency available { amountMinor currency } } } }"
    end

    it "returns the buyer's wallet balance, opening the wallet on first use" do
      stub_wallet(balance: 4_200)
      wallet = run_graphql(query).dig("data", "viewer", "wallet")
      expect(wallet).to eq("id" => BuyerGraphqlHelpers::WALLET_ID, "currency" => "USD",
                           "available" => { "amountMinor" => "4200", "currency" => "USD" })
    end

    it "rejects a malformed currency without calling core" do
      result = run_graphql(query, variables: { "currency" => "usd!" })
      expect(result["errors"].first["message"]).to include("ISO 4217")
    end

    it "is null when signed out" do
      expect(run_graphql(query, buyer_id: nil).dig("data", "viewer")).to be_nil
    end
  end
end
