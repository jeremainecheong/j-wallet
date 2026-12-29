# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Types::GiftCardType do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1
  def me = BuyerGraphqlHelpers::BUYER_ID
  def order_id = BuyerGraphqlHelpers::ORDER_ID
  def code = "abcd2345efgh6789"

  def card(status: "ACTIVE", left: 3_800, **)
    v1::GiftCard.new(code:, merchant_name: "Fern", value: usd(5_000), left_minor: left, status:,
                     to_name: "Ana", message: "Enjoy", **)
  end

  describe Types::QueryType do
    def look(as: nil)
      query = "query($c: String!) { giftCard(code: $c) " \
              "{ state yours toName message left { amountMinor } value { amountMinor } } }"
      run_graphql(query, variables: { "c" => code }, buyer_id: as).dig("data", "giftCard")
    end

    it "shows a card to whoever has its code" do
      allow(gift_cards_stub).to receive(:get_gift_card).and_return(card)
      expect(look).to include("state" => "READY", "yours" => false, "toName" => "Ana", "left" => { "amountMinor" => "3800" })
      { { status: "FROZEN" } => "CHECKING", { status: "CANCELLED" } => "CANCELLED", { left: 0 } => "EMPTY" }.each do |with, state|
        allow(gift_cards_stub).to receive(:get_gift_card).and_return(card(**with))
        expect(look["state"]).to eq(state)
      end
      allow(gift_cards_stub).to receive(:get_gift_card).and_raise(GRPC::NotFound.new("x"))
      expect(look).to be_nil
    end

    it "shows a saved card to its owner only" do
      allow(gift_cards_stub).to receive(:get_gift_card).and_return(card(owner_id: me))
      expect(look(as: me)).to include("state" => "READY", "yours" => true, "message" => "Enjoy")
      expect(look).to include("state" => "SAVED", "yours" => false, "toName" => "", "message" => "", "left" => nil)
    end

    def bought(token: nil, as: nil)
      query = "query($o: ID!, $t: String) { boughtGiftCard(orderId: $o, token: $t) { code merchantName } }"
      run_graphql(query, variables: { "o" => order_id, "t" => token }, buyer_id: as).dig("data", "boughtGiftCard")
    end

    it "gives the code to whoever bought it, once it is paid, and not to somebody who knows the order" do
      allow(gift_cards_stub).to receive(:get_sold_gift_card).and_return(card)
      expect(bought(token: gift_tokens.issue(order_id))).to eq("code" => code, "merchantName" => "Fern")
      expect([bought, bought(token: gift_tokens.issue("another")), bought(token: guest_tokens.issue(order_id)),
              bought(as: me)]).to all(be_nil)
      allow(gift_cards_stub).to receive(:get_sold_gift_card).and_return(card(buyer_id: me, status: "WAITING"))
      expect(bought(as: me)).to include("code" => nil)
    end

    it "names the shop behind a page that sells them" do
      seller = v1::GiftSeller.new(merchant_name: "Fern", currency: "USD", least_minor: 500, most_minor: 50_000)
      allow(gift_cards_stub).to receive(:get_gift_seller).and_return(seller)
      query = "{ giftShop(code: \"x\") { merchantName most { amountMinor } } }"
      expect(run_graphql(query, buyer_id: nil).dig("data", "giftShop"))
        .to eq("merchantName" => "Fern", "most" => { "amountMinor" => "50000" })
      allow(gift_cards_stub).to receive(:get_gift_seller).and_raise(GRPC::NotFound.new("x"))
      expect(run_graphql(query, buyer_id: nil)).to eq("data" => { "giftShop" => nil })
    end
  end

  describe Mutations::BuyGiftCard do
    def buy(buyer_id: nil, **input)
      query = "mutation($i: BuyGiftCardInput!) { buyGiftCard(input: $i) { order { id } token errors { code message } } }"
      variables = { "i" => { "shopCode" => "shop", "amountMinor" => "5000", "idempotencyKey" => "k",
                             **input.transform_keys(&:to_s) } }
      run_graphql(query, variables:, buyer_id:).dig("data", "buyGiftCard")
    end

    before do
      allow(gift_cards_stub).to receive(:buy_gift_card).and_return(v1::BuyGiftCardResponse.new(order: order_proto(amount: 5_000)))
    end

    it "makes the order for anyone, with a token to see the card later" do
      made = buy(toName: "Ana", toEmail: "ana@example.com")
      expect(made).to include("order" => { "id" => order_id }, "errors" => [])
      expect(gift_tokens.for?(made["token"], order_id)).to be(true)
      asked = having_attributes(shop_code: "shop", amount_minor: 5_000, to_name: "Ana", to_email: "ana@example.com", buyer_id: "")
      expect(gift_cards_stub).to have_received(:buy_gift_card).with(asked, anything)
    end

    it "sends no visitor's words or emails in the shared demo" do
      allow(SharedDemo).to receive(:on?).and_return(true)
      expect(buy(toEmail: "ana@example.com")["errors"]).to contain_exactly(include("message" => include("sends no emails")))
      buy(toName: "Rude", message: "Rude")
      expect(gift_cards_stub).to have_received(:buy_gift_card)
        .with(having_attributes(to_name: "", message: SharedDemo::GIFT_WORDS[:message]), anything)
    end

    it "says in plain words why not" do
      { GRPC::InvalidArgument.new("a gift card cannot say a web address") => /web addresses/,
        GRPC::InvalidArgument.new("to_email is not an email address") => /email address/,
        GRPC::InvalidArgument.new("a message has at most 200 characters") => /too long/,
        GRPC::NotFound.new("x") => /stopped selling/, refused("merchant_not_eligible", "x") => /not taking/,
        GRPC::Unavailable.new("x") => /Try again/ }.each do |error, words|
        allow(gift_cards_stub).to receive(:buy_gift_card).and_raise(error)
        expect(buy).to include("order" => nil, "token" => nil, "errors" => [include("message" => match(words))])
      end
    end
  end

  describe Mutations::ClaimGiftCard do
    def claim(**)
      query = "mutation($c: String!) { claimGiftCard(input: { code: $c }) { giftCard { yours } errors { code message } } }"
      run_graphql(query, variables: { "c" => code }, **)
    end

    it "saves it to the wallet of the buyer who is signed in" do
      allow(gift_cards_stub).to receive(:claim_gift_card).and_return(card(owner_id: me))
      expect(claim.dig("data", "claimGiftCard")).to eq("giftCard" => { "yours" => true }, "errors" => [])
      expect(claim(buyer_id: nil)["errors"].first.dig("extensions", "code")).to eq("UNAUTHENTICATED")
      allow(gift_cards_stub).to receive(:claim_gift_card).and_raise(refused("gift_claimed", "x"))
      expect(claim.dig("data", "claimGiftCard", "errors")).to contain_exactly(include("message" => include("already saved")))
    end
  end

  describe Mutations::ApplyCode do
    def apply(typed)
      query = "mutation($o: ID!, $c: String!) { applyCode(input: { orderId: $o, code: $c }) " \
              "{ giftCard order { id } errors { message } } }"
      run_graphql(query, variables: { "o" => order_id, "c" => typed }, buyer_id: nil).dig("data", "applyCode")
    end

    it "takes a gift card however it is typed" do
      allow(gift_cards_stub).to receive(:use_gift_card).and_return(v1::UseGiftCardResponse.new(order: order_proto))
      expect(apply(" ABCD-2345 efgh-6789 ")).to eq("giftCard" => true, "order" => { "id" => order_id }, "errors" => [])
      expect(gift_cards_stub).to have_received(:use_gift_card).with(having_attributes(code:, order_id:, buyer_id: ""), anything)
      allow(gift_cards_stub).to receive(:use_gift_card).and_raise(refused("gift_other_shop", "x"))
      expect(apply(code)["errors"]).to contain_exactly("message" => "This gift card is for another shop.")
    end

    it "tries the shop's own codes when there is no such card" do
      allow(gift_cards_stub).to receive(:use_gift_card).and_raise(GRPC::NotFound.new("x"))
      allow(discounts_stub).to receive(:apply_discount).and_return(v1::ApplyDiscountResponse.new(order: order_proto))
      expect(apply(code)).to include("giftCard" => false, "order" => { "id" => order_id })
    end
  end

  describe Mutations::RemoveGiftCards do
    it "takes them off" do
      allow(gift_cards_stub).to receive(:remove_gift_cards).and_return(v1::RemoveGiftCardsResponse.new(order: order_proto))
      query = "mutation($o: ID!) { removeGiftCards(input: { orderId: $o }) { order { id } errors { message } } }"
      expect(run_graphql(query, variables: { "o" => order_id }, buyer_id: nil).dig("data", "removeGiftCards", "order",
                                                                                   "id")).to eq(order_id)
    end
  end
end
