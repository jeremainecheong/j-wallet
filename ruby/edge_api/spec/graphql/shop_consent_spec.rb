# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::SetShopConsent do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:order_id) { BuyerGraphqlHelpers::ORDER_ID }
  let(:shop) do
    v1::ShopConsent.new(merchant_id: "m-1", merchant_name: "Corner Shop", asked: true, can_agree: true, shared: true,
                        messages: true)
  end
  let(:mutation) do
    "mutation($input: SetShopConsentInput!) { setShopConsent(input: $input) { shop { merchantName messages } errors { code } } }"
  end
  let(:answer) do
    "mutation($input: AnswerShopMessagesInput!) { answerShopMessages(input: $input) { merchantName messages errors { code } } }"
  end

  it "tells a page whether to ask, for the buyer's own orders" do
    allow(customers_stub).to receive(:get_shop_consent)
      .with(having_attributes(buyer_id: BuyerGraphqlHelpers::BUYER_ID, order_id:), any_args).and_return(shop)
    query = "query($id: ID!) { shopConsent(orderId: $id) { asked canAgree merchantName lastMessageAt } }"
    expect(run_graphql(query, variables: { "id" => order_id }).dig("data", "shopConsent"))
      .to eq("asked" => true, "canAgree" => true, "merchantName" => "Corner Shop", "lastMessageAt" => nil)
    allow(customers_stub).to receive(:get_shop_consent).and_raise(GRPC::NotFound)
    expect(run_graphql(query, variables: { "id" => order_id })["data"]).to eq("shopConsent" => nil)
    expect(run_graphql(query, variables: { "id" => order_id }, buyer_id: nil).dig("errors", 0, "extensions", "code"))
      .to eq("UNAUTHENTICATED")
  end

  it "records the choice and where it was made" do
    sources = []
    allow(customers_stub).to receive(:set_shop_consent) { |request, **| sources << request.source and shop }
    [{ "orderId" => order_id }, { "merchantId" => "m-1" }].each do |subject|
      result = run_graphql(mutation, variables: { "input" => { **subject, "shared" => true, "messages" => true } })
      expect(result.dig("data",
                        "setShopConsent")).to eq("shop" => { "merchantName" => "Corner Shop", "messages" => true },
                                                 "errors" => [])
    end
    expect(sources).to eq(%w[PAID WALLET])
    allow(customers_stub).to receive(:set_shop_consent).and_raise(GRPC::InvalidArgument)
    result = run_graphql(mutation, variables: { "input" => { "orderId" => order_id, "shared" => true, "messages" => true } })
    expect(result.dig("data", "setShopConsent", "errors")).to eq([{ "code" => "INVALID" }])
  end

  it "lists the shops the buyer shares with" do
    allow(buyers_stub).to receive(:get_buyer_account).and_return(v1::GetBuyerAccountResponse.new)
    allow(customers_stub).to receive(:list_shop_consents).and_return(v1::ListShopConsentsResponse.new(shops: [shop]))
    expect(run_graphql("{ viewer { shops { merchantId messages } } }").dig("data", "viewer", "shops"))
      .to eq([{ "merchantId" => "m-1", "messages" => true }])
  end

  it "stops messages from the link in one, without signing in" do
    allow(customers_stub).to receive(:answer_by_stop_code).with(having_attributes(code: "abc", messages: false), any_args)
                                                          .and_return(v1::ShopConsent.new(merchant_name: "Corner Shop"))
    variables = { "input" => { "code" => "abc", "messages" => false } }
    expect(run_graphql(answer, variables:, buyer_id: nil).dig("data", "answerShopMessages"))
      .to eq("merchantName" => "Corner Shop", "messages" => false, "errors" => [])
    allow(customers_stub).to receive(:answer_by_stop_code).and_raise(GRPC::NotFound)
    expect(run_graphql(answer, variables:, buyer_id: nil).dig("data", "answerShopMessages",
                                                              "errors")).to eq([{ "code" => "NOT_FOUND" }])
  end
end
