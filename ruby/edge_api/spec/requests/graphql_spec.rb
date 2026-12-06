# frozen_string_literal: true

require "rails_helper"

RSpec.describe GraphqlController, type: :request do
  let(:wallet_stub) { instance_double(PB::WalletService::Stub) }
  let(:buyer_id) { "7d5c1a2e-3f4b-4c5d-8e9f-0a1b2c3d4e5f" }
  let(:buyers_stub) { instance_double(PB::BuyersService::Stub) }
  let(:signed_out_at_ms) { 0 }

  before do
    CoreClient.stub!(buyers: buyers_stub)
    account = PB::BuyerAccount.new(buyer_id:, email: "a@example.com", sessions_valid_after_unix_ms: signed_out_at_ms)
    allow(buyers_stub).to receive(:get_buyer_account).and_return(PB::GetBuyerAccountResponse.new(account:))
  end

  def post_graphql(query, headers: {}, variables: {})
    post "/graphql", params: { query:, variables: }.to_json, headers: { "Content-Type" => "application/json" }.merge(headers)
  end

  it "identifies the buyer from a bearer token" do
    token = BuyerToken.default.issue(buyer_id)

    post_graphql("{ viewer { id } }", headers: { "Authorization" => "Bearer #{token}" })

    expect(response).to have_http_status(:ok)
    expect(json).to eq("data" => { "viewer" => { "id" => buyer_id } })
  end

  context "when the buyer signed out everywhere" do
    let(:signed_out_at_ms) { (Time.now.to_r * 1000).ceil }

    it "refuses tokens issued before, and accepts a new one" do
      old = BuyerToken.default.issue(buyer_id, now: Time.now - 60)
      post_graphql("{ viewer { id } }", headers: { "Authorization" => "Bearer #{old}" })
      expect(json).to eq("data" => { "viewer" => nil })

      fresh = BuyerToken.default.issue(buyer_id, now: Time.now + 1)
      post_graphql("{ viewer { id } }", headers: { "Authorization" => "Bearer #{fresh}" })
      expect(json).to eq("data" => { "viewer" => { "id" => buyer_id } })
    end
  end

  it "accepts sandbox buyers, who have no account" do
    allow(buyers_stub).to receive(:get_buyer_account).and_raise(GRPC::NotFound)
    token = BuyerToken.default.issue(buyer_id)

    post_graphql("{ viewer { id } }", headers: { "Authorization" => "Bearer #{token}" })

    expect(json).to eq("data" => { "viewer" => { "id" => buyer_id } })
  end

  it "treats a bad token as signed out" do
    post_graphql("{ viewer { id } }", headers: { "Authorization" => "Bearer nope" })

    expect(json).to eq("data" => { "viewer" => nil })
  end

  it "answers 400, not 500, for a query that is not a string or variables that are not an object" do
    post "/graphql", params: { query: 5 }.to_json, headers: { "Content-Type" => "application/json" }
    expect(response).to have_http_status(:bad_request)

    post "/graphql", params: { query: "{ viewer { id } }", variables: "[[" }.to_json,
                     headers: { "Content-Type" => "application/json" }
    expect(response).to have_http_status(:bad_request)
    expect(json["errors"].first["message"]).to include("variables")
  end

  it "does not require a merchant API key" do
    post_graphql("{ viewer { id } }")

    expect(response).to have_http_status(:ok)
  end

  it "serves checkout through core" do
    CoreClient.stub!(wallet: wallet_stub)
    allow(orders_stub).to receive(:get_order).and_return(PB::GetOrderResponse.new(order: grpc_order))
    allow(wallet_stub).to receive_messages(
      open_wallet: PB::OpenWalletResponse.new(wallet_id: "w-1"),
      get_balance: PB::GetBalanceResponse.new(available: PB::Money.new(amount_minor: 5_000, currency: "USD"))
    )
    token = BuyerToken.default.issue(buyer_id)

    post_graphql("query($id: ID!) { checkout(orderId: $id) { fundingOptions { kind enabled } } }",
                 headers: { "Authorization" => "Bearer #{token}" }, variables: { id: grpc_order.id })

    expect(json.dig("data", "checkout", "fundingOptions")).to eq(
      [{ "kind" => "WALLET", "enabled" => true }, { "kind" => "CARD", "enabled" => true },
       { "kind" => "SPLIT", "enabled" => false }]
    )
  end
end
