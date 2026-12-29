# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::ApproveOrder do
  include BuyerGraphqlHelpers

  let(:mutation) do
    <<~GRAPHQL
      mutation($input: ApproveOrderInput!) {
        approveOrder(input: $input) {
          order { id status }
          payment { id fundingKind amount { amountMinor currency } }
          paymentAttempt { id status clientSecret }
          fundingPlan { id status walletAmount { amountMinor } cardAmount { amountMinor } failureCode }
          errors { code message }
        }
      }
    GRAPHQL
  end

  def approve(funding_kind: "WALLET", key: "attempt-1", payment_method: nil, wallet_amount: nil, expected: nil, **)
    input = { "orderId" => BuyerGraphqlHelpers::ORDER_ID, "fundingKind" => funding_kind, "idempotencyKey" => key }
    input["stripePaymentMethodId"] = payment_method if payment_method
    input["expectedMinor"] = expected.to_s if expected
    input["walletAmountMinor"] = wallet_amount.to_s if wallet_amount
    run_graphql(mutation, variables: { "input" => input }, **)
  end

  before do
    stub_order
    stub_wallet(balance: 10_000)
  end

  it "pays from the buyer's wallet with the buyer as idempotency actor" do
    paid = order_proto(status: :ORDER_STATUS_COMPLETED)
    allow(orders_stub).to receive(:pay_with_wallet).and_return(
      Jwallet::Core::V1::PayWithWalletResponse.new(payment_id: "pay-1", journal_id: "j-1", fee: usd(73), order: paid)
    )

    payload = approve.dig("data", "approveOrder")

    expect(payload).to eq(
      "order" => { "id" => BuyerGraphqlHelpers::ORDER_ID, "status" => "COMPLETED" },
      "payment" => { "id" => "pay-1", "fundingKind" => "WALLET", "amount" => { "amountMinor" => "2500", "currency" => "USD" } },
      "paymentAttempt" => nil,
      "fundingPlan" => nil,
      "errors" => []
    )
    expect(orders_stub).to have_received(:pay_with_wallet).with(
      having_attributes(order_id: BuyerGraphqlHelpers::ORDER_ID, wallet_id: BuyerGraphqlHelpers::WALLET_ID,
                        idempotency: having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "attempt-1")),
      hash_including(:deadline)
    )
  end

  it "charges only the price the buyer was shown" do
    allow(orders_stub).to receive(:pay_with_wallet).with(having_attributes(expected_minor: 2_000), anything)
                                                   .and_raise(refused("price_changed", "now 2500"))
    %w[WALLET SPLIT].each do |funding_kind|
      payload = approve(funding_kind:, payment_method: "pm_card_visa", expected: 2_000).dig("data", "approveOrder")
      expect(payload["errors"].first).to include("code" => "PRICE_CHANGED", "message" => /Nothing was charged/)
    end
  end

  it "takes off a code that stopped working, so the next try is for the full price" do
    allow(orders_stub).to receive(:pay_with_wallet).and_raise(refused("discount_gone", "expired"))
    allow(discounts_stub).to receive(:remove_discount)
      .and_return(Jwallet::Core::V1::RemoveDiscountResponse.new(order: order_proto))
    payload = approve.dig("data", "approveOrder")
    expect(payload["errors"].first["code"]).to eq("CODE_GONE")
    expect(discounts_stub).to have_received(:remove_discount).with(having_attributes(order_id: BuyerGraphqlHelpers::ORDER_ID),
                                                                   anything)
  end

  it "uses the reward the buyer was shown and says what the payment earned" do
    outcome = Jwallet::Core::V1::RewardOutcome.new(used_minor: 450, earned_minor: 0, stamps_earned: 1, stamps: 1, credit_minor: 0)
    allow(orders_stub).to receive(:pay_with_wallet)
      .with(having_attributes(reward_minor: 450), anything)
      .and_return(Jwallet::Core::V1::PayWithWalletResponse.new(payment_id: "pay-1", order: order_proto, reward: outcome))
    result = run_graphql(<<~GRAPHQL)
      mutation {
        approveOrder(input: { orderId: "#{BuyerGraphqlHelpers::ORDER_ID}", fundingKind: WALLET, idempotencyKey: "k", rewardMinor: "450" }) {
          reward { stampsEarned stamps used { amountMinor currency } earned { amountMinor } credit { amountMinor } }
        }
      }
    GRAPHQL
    expect(result.dig("data", "approveOrder", "reward")).to eq(
      "stampsEarned" => 1, "stamps" => 1, "used" => { "amountMinor" => "450", "currency" => "USD" },
      "earned" => { "amountMinor" => "0" }, "credit" => { "amountMinor" => "0" }
    )
  end

  it "says when the reward is no longer what the buyer was shown" do
    allow(orders_stub).to receive(:pay_with_wallet).and_raise(refused("reward_changed", "the reward is no longer available"))
    expect(approve.dig("data", "approveOrder", "errors", 0, "code")).to eq("REWARD_CHANGED")
  end

  it "reports insufficient funds as a user error" do
    allow(orders_stub).to receive(:pay_with_wallet).and_raise(GRPC::FailedPrecondition.new("insufficient funds"))

    payload = approve.dig("data", "approveOrder")

    expect(payload["payment"]).to be_nil
    expect(payload["errors"]).to eq(
      [{ "code" => "INSUFFICIENT_FUNDS", "message" => "Your J-Wallet balance does not cover this order" }]
    )
  end

  it "returns the current order when it can no longer be paid" do
    allow(orders_stub).to receive(:pay_with_wallet).and_raise(GRPC::FailedPrecondition.new("order is COMPLETED"))
    allow(orders_stub).to receive(:get_order).and_return(
      Jwallet::Core::V1::GetOrderResponse.new(order: order_proto),
      Jwallet::Core::V1::GetOrderResponse.new(order: order_proto(status: :ORDER_STATUS_COMPLETED))
    )

    payload = approve.dig("data", "approveOrder")

    expect(payload["errors"].map { |e| e["code"] }).to eq(["NOT_PAYABLE"])
    expect(payload.dig("order", "status")).to eq("COMPLETED")
  end

  it "asks for a retry with the same key when the outcome is unknown" do
    allow(orders_stub).to receive(:pay_with_wallet).and_raise(GRPC::DeadlineExceeded.new("slow"))

    expect(approve.dig("data", "approveOrder", "errors", 0, "code")).to eq("RETRY")
  end

  it "reports a reused idempotency key as invalid" do
    allow(orders_stub).to receive(:pay_with_wallet).and_raise(GRPC::InvalidArgument.new("key reused with different parameters"))

    expect(approve.dig("data", "approveOrder", "errors", 0)).to include("code" => "INVALID")
  end

  describe "by card" do
    before do
      allow(card_payments_stub).to receive(:start_card_payment)
        .and_return(Jwallet::Core::V1::StartCardPaymentResponse.new(attempt: attempt_proto))
    end

    it "starts an attempt in core and its PaymentWorkflow" do
      payload = approve(funding_kind: "CARD", payment_method: "pm_card_visa").dig("data", "approveOrder")

      expect(payload).to include("payment" => nil, "errors" => [],
                                 "paymentAttempt" => { "id" => BuyerGraphqlHelpers::ATTEMPT_ID, "status" => "PENDING",
                                                       "clientSecret" => nil })
      expect(card_payments_stub).to have_received(:start_card_payment).with(
        having_attributes(order_id: BuyerGraphqlHelpers::ORDER_ID, stripe_payment_method_id: "pm_card_visa", buyer_id: BuyerGraphqlHelpers::BUYER_ID,
                          idempotency: having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "attempt-1")),
        hash_including(:deadline)
      )
      expect(workflows).to have_received(:start).with(having_attributes(attempt_id: BuyerGraphqlHelpers::ATTEMPT_ID))
    end

    it "requires a payment method" do
      payload = approve(funding_kind: "CARD").dig("data", "approveOrder")

      expect(payload["errors"].map { |e| e["code"] }).to eq(["INVALID"])
      expect(card_payments_stub).not_to have_received(:start_card_payment)
    end

    it "asks for a retry with the same key when the workflow cannot start" do
      allow(workflows).to receive(:start).and_raise(Temporalio::Error::RPCError.new("down", code: 14, raw_grpc_status: nil))

      expect(approve(funding_kind: "CARD", payment_method: "pm_card_visa").dig("data", "approveOrder", "errors", 0, "code"))
        .to eq("RETRY")
    end

    it "reports an order already being paid as not payable" do
      allow(card_payments_stub).to receive(:start_card_payment).and_raise(GRPC::FailedPrecondition.new("order is APPROVED"))
      allow(card_payments_stub).to receive(:get_card_payment).and_raise(GRPC::NotFound)

      expect(approve(funding_kind: "CARD", payment_method: "pm_card_visa").dig("data", "approveOrder", "errors", 0, "code"))
        .to eq("NOT_PAYABLE")
    end

    context "when the buyer's earlier attempt is still live" do
      let(:earlier) { attempt_proto.tap { it.buyer_id = BuyerGraphqlHelpers::BUYER_ID } }

      before do
        allow(card_payments_stub).to receive(:start_card_payment).and_raise(GRPC::FailedPrecondition.new("order is APPROVED"))
        allow(card_payments_stub).to receive(:get_card_payment)
          .with(having_attributes(order_id: BuyerGraphqlHelpers::ORDER_ID), anything)
          .and_return(Jwallet::Core::V1::GetCardPaymentResponse.new(attempt: earlier))
      end

      it "hands it back and starts its workflow, for a retry with a new key" do
        payload = approve(funding_kind: "CARD", payment_method: "pm_card_visa").dig("data", "approveOrder")

        expect(payload).to include("errors" => [], "paymentAttempt" => include("id" => BuyerGraphqlHelpers::ATTEMPT_ID))
        expect(workflows).to have_received(:start).with(having_attributes(attempt_id: BuyerGraphqlHelpers::ATTEMPT_ID))
      end

      it "says a payment is in progress when the retry uses another card" do
        payload = approve(funding_kind: "CARD", payment_method: "pm_card_mastercard").dig("data", "approveOrder")

        expect(payload["errors"])
          .to eq([{ "code" => "NOT_PAYABLE", "message" => "A card payment for this order is already in progress" }])
        expect(workflows).not_to have_received(:start)
      end

      it "does not hand over another buyer's attempt" do
        earlier.buyer_id = SecureRandom.uuid

        payload = approve(funding_kind: "CARD", payment_method: "pm_card_visa").dig("data", "approveOrder")

        expect(payload.dig("errors", 0, "message")).to eq("This order can no longer be paid")
        expect(payload["paymentAttempt"]).to be_nil
      end
    end
  end

  describe "split between wallet and card" do
    let(:v1) { Jwallet::Core::V1 }
    let(:card_leg) do
      v1::CardAttemptToRun.new(attempt_id: BuyerGraphqlHelpers::ATTEMPT_ID, kind: "capture", order_id: BuyerGraphqlHelpers::ORDER_ID,
                               amount: usd(1_500), capture_method: "automatic", stripe_payment_method_id: "pm_card_visa")
    end

    def plan(status: "EXECUTING", failure_code: "")
      v1::FundingPlan.new(id: "plan-1", order_id: BuyerGraphqlHelpers::ORDER_ID, buyer_id: BuyerGraphqlHelpers::BUYER_ID,
                          wallet_id: BuyerGraphqlHelpers::WALLET_ID, wallet_amount: usd(1_000), card_amount: usd(1_500),
                          stripe_payment_method_id: "pm_card_visa", status:, failure_code:)
    end

    before do
      stub_wallet(balance: 1_000)
      allow(funding_stub).to receive_messages(
        approve_funding_plan: v1::ApproveFundingPlanResponse.new(plan: plan(status: "APPROVED")),
        execute_funding_plan: v1::ExecuteFundingPlanResponse.new(plan:, card_attempt: card_leg)
      )
      allow(card_payments_stub).to receive(:get_card_payment)
        .and_return(v1::GetCardPaymentResponse.new(attempt: attempt_proto))
    end

    it "approves the whole balance as the wallet leg, executes the plan and starts the card leg's workflow" do
      payload = approve(funding_kind: "SPLIT", payment_method: "pm_card_visa").dig("data", "approveOrder")

      expect(payload).to include("errors" => [], "paymentAttempt" => include("id" => BuyerGraphqlHelpers::ATTEMPT_ID),
                                 "fundingPlan" => include("status" => "EXECUTING", "cardAmount" => { "amountMinor" => "1500" }))
      buyer = having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "attempt-1")
      expect(funding_stub).to have_received(:approve_funding_plan).with(
        having_attributes(order_id: BuyerGraphqlHelpers::ORDER_ID, buyer_id: BuyerGraphqlHelpers::BUYER_ID, idempotency: buyer,
                          wallet_id: BuyerGraphqlHelpers::WALLET_ID, wallet_amount_minor: 1_000, card_amount_minor: 1_500,
                          stripe_payment_method_id: "pm_card_visa"),
        hash_including(:deadline)
      )
      expect(funding_stub).to have_received(:execute_funding_plan).with(having_attributes(idempotency: buyer), anything)
      expect(workflows).to have_received(:start).with(card_leg)
    end

    it "leaves the card enough to charge when the balance almost covers the order" do
      stub_wallet(balance: 2_490)

      approve(funding_kind: "SPLIT", payment_method: "pm_card_visa")

      expect(funding_stub).to have_received(:approve_funding_plan)
        .with(having_attributes(wallet_amount_minor: 2_450, card_amount_minor: 50), anything)
    end

    it "uses the wallet amount the buyer chose" do
      approve(funding_kind: "SPLIT", payment_method: "pm_card_visa", wallet_amount: 400)

      expect(funding_stub).to have_received(:approve_funding_plan)
        .with(having_attributes(wallet_amount_minor: 400, card_amount_minor: 2_100), anything)
    end

    it "reports a plan the balance no longer covers without starting a card payment" do
      allow(funding_stub).to receive(:execute_funding_plan)
        .and_return(v1::ExecuteFundingPlanResponse.new(plan: plan(status: "FAILED", failure_code: "insufficient_funds")))

      payload = approve(funding_kind: "SPLIT", payment_method: "pm_card_visa").dig("data", "approveOrder")

      expect(payload["errors"].map { it["code"] }).to eq(["INSUFFICIENT_FUNDS"])
      expect(payload["fundingPlan"]).to include("status" => "FAILED", "failureCode" => "insufficient_funds")
      expect(workflows).not_to have_received(:start)
    end

    it "rejects a wallet leg that is empty or covers the whole order" do
      [0, 2_500].each do |amount|
        payload = approve(funding_kind: "SPLIT", payment_method: "pm_card_visa", wallet_amount: amount).dig("data",
                                                                                                            "approveOrder")
        expect(payload["errors"].map { it["code"] }).to eq(["INVALID"])
      end
      expect(funding_stub).not_to have_received(:approve_funding_plan)
    end

    it "needs a card and a CAPTURE order" do
      expect(approve(funding_kind: "SPLIT").dig("data", "approveOrder", "errors", 0, "code")).to eq("INVALID")

      stub_order(order_proto(intent: :ORDER_INTENT_AUTHORIZE))
      expect(approve(funding_kind: "SPLIT", payment_method: "pm_card_visa").dig("data", "approveOrder", "errors", 0, "code"))
        .to eq("NOT_PAYABLE")
    end
  end

  it "rejects an empty idempotency key" do
    expect(approve(key: "").dig("data", "approveOrder", "errors", 0, "code")).to eq("INVALID")
  end

  it "requires a signed-in buyer" do
    result = approve(buyer_id: nil)

    expect(result["errors"].map { |e| e.dig("extensions", "code") }).to eq(["UNAUTHENTICATED"])
  end
end
