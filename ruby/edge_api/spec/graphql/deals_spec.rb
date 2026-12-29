# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Types::DealType do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1
  def deal = v1::Deal.new(id: "d-1", merchant_id: "m-1", price: usd(5_000), value: usd(5_500), active: true)

  describe Types::QueryType do
    let(:query) do
      "query($s: DealShop!) { shopDeals(shop: $s) { merchantId merchantName " \
        "deals { id price { amountMinor } value { amountMinor } } } }"
    end

    def ask(shop) = run_graphql(query, variables: { "s" => shop }, buyer_id: nil)

    it "shows what a shop sells, to anyone, by whatever of its they are paying" do
      found = v1::ListShopDealsResponse.new(merchant_id: "m-1", merchant_name: "Fern", deals: [deal])
      allow(deals_stub).to receive(:list_shop_deals).and_return(found)
      expect(ask("tillSaleCode" => "abc").dig("data", "shopDeals")).to eq(
        "merchantId" => "m-1", "merchantName" => "Fern",
        "deals" => [{ "id" => "d-1", "price" => { "amountMinor" => "5000" }, "value" => { "amountMinor" => "5500" } }]
      )
      asked = having_attributes(shop: :till_sale_code, currency: "USD")
      expect(deals_stub).to have_received(:list_shop_deals).with(asked, anything)
    end

    it "is null when there is nothing to buy or core cannot say" do
      allow(deals_stub).to receive(:list_shop_deals).and_return(v1::ListShopDealsResponse.new(merchant_id: "m-1"))
      expect(ask("orderId" => "o-1")).to eq("data" => { "shopDeals" => nil })
      allow(deals_stub).to receive(:list_shop_deals).and_raise(GRPC::Unavailable.new("x"))
      expect(ask("orderId" => "o-1")).to eq("data" => { "shopDeals" => nil })
    end

    it "wants exactly one shop" do
      expect(ask({ "orderId" => "o-1", "merchantId" => "m-1" })["errors"]).not_to be_empty
    end
  end

  describe Types::BuyerShopType do
    it "tells a buyer what they have to spend where" do
      shops = [v1::BuyerShop.new(merchant_id: "m-1", merchant_name: "Fern", held: usd(4_400), frozen: usd(0), deals: [deal])]
      allow(deals_stub).to receive(:list_buyer_shops).and_return(v1::ListBuyerShopsResponse.new(shops:))
      found = run_graphql("{ viewer { prepaid { merchantName held { amountMinor } deals { id } } } }")
      expect(found.dig("data", "viewer", "prepaid")).to eq(
        [{ "merchantName" => "Fern", "held" => { "amountMinor" => "4400" }, "deals" => [{ "id" => "d-1" }] }]
      )
    end
  end

  describe Mutations::BuyDeal do
    def buy(**)
      query = "mutation($i: BuyDealInput!) { buyDeal(input: $i) { order { id } errors { code message } } }"
      run_graphql(query, variables: { "i" => { "dealId" => "d-1", "idempotencyKey" => "k" } }, **)
    end

    it "makes the order for the signed-in buyer" do
      allow(deals_stub).to receive(:buy_deal).and_return(v1::BuyDealResponse.new(order: order_proto(amount: 5_000)))
      expect(buy.dig("data", "buyDeal")).to eq("order" => { "id" => BuyerGraphqlHelpers::ORDER_ID }, "errors" => [])
      asked = having_attributes(deal_id: "d-1", buyer_id: BuyerGraphqlHelpers::BUYER_ID)
      expect(deals_stub).to have_received(:buy_deal).with(asked, anything)
      expect(buy(buyer_id: nil)["errors"].first.dig("extensions", "code")).to eq("UNAUTHENTICATED")
    end

    it "says in plain words why it cannot be bought" do
      { refused("deal_gone", "x") => ["SOLD_OUT", /stopped selling/], GRPC::NotFound.new("x") => ["SOLD_OUT", /stopped selling/],
        refused("deal_too_much_held", "x") => ["LIMIT_EXCEEDED", /plenty/],
        refused("merchant_not_eligible", "x") => ["NOT_PAYABLE", /not taking/],
        GRPC::Unavailable.new("x") => ["RETRY", /Try again/] }.each do |error, (code, message)|
        allow(deals_stub).to receive(:buy_deal).and_raise(error)
        expect(buy.dig("data", "buyDeal", "errors")).to contain_exactly(include("code" => code, "message" => match(message)))
      end
    end
  end
end
