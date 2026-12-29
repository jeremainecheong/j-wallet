# frozen_string_literal: true

require_relative "support"

RSpec.describe Mutations::ClaimReward do
  include BuyerGraphqlHelpers

  let(:card_payments) { instance_double(Jwallet::Core::V1::CardPaymentsService::Stub) }
  let(:earned) do
    Jwallet::Core::V1::EarnedReward.new(merchant_name: "Corner Shop", program: stamp_card, stamps_earned: 1,
                                        claim_until: Google::Protobuf::Timestamp.new(seconds: 1_798_600_000))
  end
  let(:token) { guest_tokens.issue(BuyerGraphqlHelpers::ATTEMPT_ID) }

  before do
    allow(self).to receive(:card_payments_stub).and_return(card_payments)
    allow(card_payments).to receive(:get_card_payment)
      .and_return(Jwallet::Core::V1::GetCardPaymentResponse.new(attempt: attempt_proto(buyer_id: "")))
    allow(rewards_stub).to receive_messages(get_earned_reward: earned, claim_reward: Jwallet::Core::V1::ClaimRewardResponse.new)
  end

  def order_id = BuyerGraphqlHelpers::ORDER_ID

  def claim(buyer_id: nil, **input)
    query = <<~GRAPHQL
      mutation($input: ClaimRewardInput!) { claimReward(input: $input) { reward { stampsEarned claimUntil } errors { code } } }
    GRAPHQL
    run_graphql(query, buyer_id:, variables: { input: { guestToken: token, **input }.transform_keys(&:to_s) }).dig("data",
                                                                                                                   "claimReward")
  end

  describe "Query.earnedReward" do
    it "tells whoever paid without an account what they can keep, and nobody who only knows the order" do
      query = "query($t: String) { earnedReward(guestToken: $t) { merchantName stampsEarned claimUntil program { every } } }"
      expect(run_graphql(query, buyer_id: nil, variables: { "t" => token }).dig("data", "earnedReward"))
        .to eq("merchantName" => "Corner Shop", "stampsEarned" => 1, "claimUntil" => "2026-12-30T03:06:40Z",
               "program" => { "every" => 10 })
      expect(rewards_stub).to have_received(:get_earned_reward).with(have_attributes(order_id:, buyer_id: ""), any_args)

      expect(run_graphql(query, buyer_id: nil, variables: { "t" => "nope" }).dig("data", "earnedReward")).to be_nil
      expect(run_graphql("{ earnedReward(orderId: \"#{order_id}\") { stamps } }", buyer_id: nil)["errors"]).not_to be_empty
    end

    it "tells a buyer what their own order earned, and is null when that is nothing" do
      query = "{ earnedReward(orderId: \"#{order_id}\") { credit { amountMinor currency } } }"
      expect(run_graphql(query).dig("data", "earnedReward")).to eq("credit" => { "amountMinor" => "0", "currency" => "USD" })
      expect(rewards_stub).to have_received(:get_earned_reward)
        .with(have_attributes(order_id:, buyer_id: BuyerGraphqlHelpers::BUYER_ID), any_args)
      allow(rewards_stub).to receive(:get_earned_reward).and_raise(GRPC::NotFound)
      expect(run_graphql(query)).to eq("data" => { "earnedReward" => nil })
    end
  end

  describe "Mutation.claimReward" do
    it "keeps it for an address, or gives it to the signed-in buyer" do
      expect(claim(email: " ines@example.com ")).to eq("reward" => nil, "errors" => [])
      expect(rewards_stub).to have_received(:claim_reward)
        .with(have_attributes(order_id:, email: "ines@example.com", buyer_id: ""), any_args)

      allow(rewards_stub).to receive(:claim_reward).and_return(Jwallet::Core::V1::ClaimRewardResponse.new(reward: earned))
      expect(claim(buyer_id: BuyerGraphqlHelpers::BUYER_ID)["reward"]).to include("stampsEarned" => 1)
      expect(rewards_stub).to have_received(:claim_reward)
        .with(have_attributes(order_id:, email: "", buyer_id: BuyerGraphqlHelpers::BUYER_ID), any_args)
    end

    it "needs the token of the payment, not only its order" do
      expect(claim(email: "ines@example.com", guestToken: order_id)["errors"]).to eq([{ "code" => "NOT_FOUND" }])
      expect(rewards_stub).not_to have_received(:claim_reward)
    end

    it "says when it is too late, or the address is wrong" do
      allow(rewards_stub).to receive(:claim_reward).and_raise(refused("reward_not_claimable", "late"))
      expect(claim(email: "ines@example.com")["errors"]).to eq([{ "code" => "NOT_FOUND" }])
      allow(rewards_stub).to receive(:claim_reward).and_raise(GRPC::InvalidArgument)
      expect(claim(email: "ines")["errors"]).to eq([{ "code" => "INVALID" }])
    end

    it "takes no address in the shared demo, and not many from one place" do
      stub_const("ENV", ENV.to_h.merge("JWALLET_SHARED_DEMO" => "1"))
      expect(claim(email: "ines@example.com")["errors"]).to eq([{ "code" => "NOT_ALLOWED" }])
      stub_const("AddressLimits::LIMITS", AddressLimits::LIMITS.merge(claim_reward: [0, 15.minutes]))
      expect(claim(email: "ines@example.com")["errors"]).to eq([{ "code" => "RATE_LIMITED" }])
    end
  end

  it "uses a reward with a card" do
    asked = have_attributes(reward_minor: 450, buyer_id: BuyerGraphqlHelpers::BUYER_ID)
    allow(card_payments).to receive(:start_card_payment)
      .with(asked, any_args).and_return(Jwallet::Core::V1::StartCardPaymentResponse.new(attempt: attempt_proto))
    allow(orders_stub).to receive(:get_order).and_return(Jwallet::Core::V1::GetOrderResponse.new(order: order_proto))
    paid = run_graphql(<<~GRAPHQL)
      mutation { approveOrder(input: { orderId: "#{order_id}", fundingKind: CARD, idempotencyKey: "k", rewardMinor: "450",
                                       stripePaymentMethodId: "pm_card_visa" }) { errors { code } } }
    GRAPHQL
    expect(paid.dig("data", "approveOrder", "errors")).to eq([])
  end
end
