# frozen_string_literal: true

require_relative "support"

RSpec.describe Mutations::OpenPaymentLinkOrder do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1

  def link(**)
    Jwallet::Core::V1::PaymentLink.new(code: "k7m2xq9rtb", title: "Tips", merchant_name: "Kinfolk", minimum: usd(100),
                                       maximum: usd(1_000_000), pricing: :PAYMENT_LINK_PRICING_OPEN,
                                       availability: :PAYMENT_LINK_AVAILABILITY_OPEN, **)
  end

  describe "Query.paymentLink" do
    let(:query) do
      <<~GRAPHQL
        { paymentLink(code: "k7m2xq9rtb") {
            code title description merchantName pricing availability remaining amount { amountMinor } minimum { amountMinor }
            maximum { amountMinor }
        } }
      GRAPHQL
    end

    it "shows anyone with the address what is for sale" do
      asked = having_attributes(code: "k7m2xq9rtb")
      found = v1::ResolvePaymentLinkResponse.new(payment_link: link)
      allow(payment_links_stub).to receive(:resolve_payment_link).with(asked, anything).and_return(found)
      expect(run_graphql(query, buyer_id: nil).dig("data", "paymentLink")).to eq(
        "code" => "k7m2xq9rtb", "title" => "Tips", "description" => nil, "merchantName" => "Kinfolk", "pricing" => "OPEN",
        "availability" => "OPEN", "remaining" => nil, "amount" => nil, "minimum" => { "amountMinor" => "100" },
        "maximum" => { "amountMinor" => "1000000" }
      )
    end

    it "is null for an address that does not exist" do
      allow(payment_links_stub).to receive(:resolve_payment_link).and_raise(GRPC::NotFound)
      expect(run_graphql(query, buyer_id: nil)).to eq("data" => { "paymentLink" => nil })
    end
  end

  describe "Query.paymentLinkReward" do
    let(:query) { '{ paymentLinkReward(code: "k7m2xq9rtb") { usable { amountMinor } shop { merchantName } } }' }

    it "says what the shop gives back, to anyone" do
      asked = having_attributes(payment_link_code: "k7m2xq9rtb", order_id: "", buyer_id: "")
      found = v1::GetOrderRewardResponse.new(reward: v1::BuyerReward.new(merchant_name: "Kinfolk", credit: usd(0)))
      allow(rewards_stub).to receive(:get_order_reward).with(asked, anything).and_return(found)
      expect(run_graphql(query, buyer_id: nil).dig("data", "paymentLinkReward"))
        .to eq("usable" => { "amountMinor" => "0" }, "shop" => { "merchantName" => "Kinfolk" })
    end

    it "is null when there is nothing to earn" do
      expect(run_graphql(query)).to eq("data" => { "paymentLinkReward" => nil })
    end
  end

  describe "Mutation.openPaymentLinkOrder" do
    let(:mutation) do
      <<~GRAPHQL
        mutation { openPaymentLinkOrder(input: { code: "k7m2xq9rtb", amountMinor: "500", idempotencyKey: "buy-1" }) {
          order { id } errors { code message }
        } }
      GRAPHQL
    end

    def open_order = run_graphql(mutation, buyer_id: nil).dig("data", "openPaymentLinkOrder")

    it "makes the order without an account" do
      allow(payment_links_stub).to receive(:open_payment_link_order)
        .and_return(v1::OpenPaymentLinkOrderResponse.new(order: order_proto))
      expect(open_order).to eq("order" => { "id" => BuyerGraphqlHelpers::ORDER_ID }, "errors" => [])
      expect(payment_links_stub).to have_received(:open_payment_link_order) do |request, **|
        expect(request.idempotency.to_h).to eq(actor: "payment_link:k7m2xq9rtb", key: "buy-1")
        expect(request.amount_minor).to eq(500)
      end
    end

    it "says when the last one has gone" do
      allow(payment_links_stub).to receive(:open_payment_link_order).and_raise(refused("sold_out", "sold out"))
      expect(open_order).to include("order" => nil, "errors" => [include("code" => "SOLD_OUT")])
    end

    it "asks for a retry when core cannot be reached" do
      allow(payment_links_stub).to receive(:open_payment_link_order).and_raise(GRPC::Unavailable)
      expect(open_order["errors"]).to match([include("code" => "RETRY")])
    end
  end

  describe "Mutation.payAsGuest" do
    let(:mutation) do
      <<~GRAPHQL
        mutation($email: String) {
          payAsGuest(input: { orderId: "#{BuyerGraphqlHelpers::ORDER_ID}", stripePaymentMethodId: "pm_card_visa",
                              receiptEmail: $email, idempotencyKey: "pay-1" }) {
            order { id } paymentAttempt { id status } guestToken errors { code message }
          }
        }
      GRAPHQL
    end

    before { stub_order }

    def pay(email: "ana@example.com") = run_graphql(mutation, buyer_id: nil, variables: { email: }).dig("data", "payAsGuest")

    it "starts the card payment and hands back a token that follows only that payment" do
      attempt = attempt_proto(buyer_id: "")
      allow(card_payments_stub).to receive_messages(
        start_card_payment: v1::StartCardPaymentResponse.new(attempt:),
        get_card_payment: v1::GetCardPaymentResponse.new(attempt:)
      )
      paid = pay

      expect(paid).to include("errors" => [], "paymentAttempt" => include("id" => BuyerGraphqlHelpers::ATTEMPT_ID))
      expect(workflows).to have_received(:start).with(attempt)
      expect(card_payments_stub).to have_received(:start_card_payment) do |request, **|
        expect(request.idempotency.to_h).to eq(actor: "guest:#{BuyerGraphqlHelpers::ORDER_ID}", key: "pay-1")
        expect(request).to have_attributes(buyer_id: "", receipt_email: "ana@example.com")
      end

      follow = run_graphql("query($token: String!) { guestPayment(token: $token) { id } }",
                           buyer_id: nil, variables: { token: paid["guestToken"] })
      expect(follow.dig("data", "guestPayment", "id")).to eq(BuyerGraphqlHelpers::ATTEMPT_ID)
    end

    it "does not charge when the last one has gone" do
      allow(card_payments_stub).to receive(:start_card_payment).and_raise(refused("sold_out", "sold out"))
      expect(pay).to include("paymentAttempt" => nil, "guestToken" => nil, "errors" => [include("code" => "SOLD_OUT")])
      expect(workflows).not_to have_received(:start)
    end

    it "points at a mistyped receipt address" do
      allow(card_payments_stub).to receive(:start_card_payment).and_raise(GRPC::InvalidArgument.new("receipt_email is invalid"))
      expect(pay(email: "ana@").fetch("errors")).to match([include("code" => "INVALID", "message" => /email/)])
    end

    it "slows down someone trying card after card" do
      Rails.cache.clear
      stub_const("AddressLimits::LIMITS", AddressLimits::LIMITS.merge(guest_payment: [0, 15.minutes]))
      expect(pay["errors"]).to match([include("code" => "RATE_LIMITED")])
    end
  end

  it "shows nothing for a guest token that is not genuine" do
    result = run_graphql('{ guestPayment(token: "nope") { id } }', buyer_id: nil)
    expect(result).to eq("data" => { "guestPayment" => nil })
  end
end
