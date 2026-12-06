# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::TopUpWallet do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:mutation) do
    <<~GRAPHQL
      mutation($input: TopUpWalletInput!) {
        topUpWallet(input: $input) {
          topup { id walletId status amount { amountMinor currency } paymentAttempt { id orderId status } }
          paymentAttempt { id status }
          errors { code message }
        }
      }
    GRAPHQL
  end
  let(:card_attempt) do
    v1::CardAttemptToRun.new(attempt_id: BuyerGraphqlHelpers::ATTEMPT_ID, kind: "topup", amount: usd(5_000),
                             capture_method: "automatic", stripe_payment_method_id: "pm_card_visa")
  end
  let(:topup) do
    v1::Topup.new(id: "topup-1", wallet_id: BuyerGraphqlHelpers::WALLET_ID, amount: usd(5_000), status: "PENDING",
                  payment_attempt_id: BuyerGraphqlHelpers::ATTEMPT_ID)
  end
  let(:attempt) do
    v1::CardPaymentAttempt.new(attempt_id: BuyerGraphqlHelpers::ATTEMPT_ID, kind: "TOPUP", status: :CARD_PAYMENT_STATUS_PENDING,
                               amount: usd(5_000), capture_method: "automatic", stripe_payment_method_id: "pm_card_visa")
  end

  def top_up(amount: "5000", key: "topup-key", payment_method: "pm_card_visa", **)
    input = { "amountMinor" => amount, "stripePaymentMethodId" => payment_method, "idempotencyKey" => key }
    run_graphql(mutation, variables: { "input" => input }, **)
  end

  before do
    stub_wallet(balance: 0)
    allow(funding_stub).to receive(:start_topup).and_return(v1::StartTopupResponse.new(topup:, card_attempt:))
    allow(card_payments_stub).to receive(:get_card_payment).and_return(v1::GetCardPaymentResponse.new(attempt:))
  end

  it "passes on a KYC limit refusal without starting a payment" do
    allow(funding_stub).to receive(:start_topup).and_raise(refused("topup_limit_exceeded", "USD 0.00 is left"))
    expect(top_up.dig("data", "topUpWallet", "errors")).to eq([{ "code" => "LIMIT_EXCEEDED", "message" => "USD 0.00 is left" }])
    expect(workflows).not_to have_received(:start)
  end

  it "starts a top-up of the buyer's own wallet and its PaymentWorkflow" do
    payload = top_up.dig("data", "topUpWallet")

    expect(payload).to include(
      "errors" => [],
      "topup" => include("id" => "topup-1", "status" => "PENDING", "amount" => { "amountMinor" => "5000", "currency" => "USD" },
                         "paymentAttempt" => { "id" => BuyerGraphqlHelpers::ATTEMPT_ID, "orderId" => nil, "status" => "PENDING" })
    )
    expect(funding_stub).to have_received(:start_topup).with(
      having_attributes(wallet_id: BuyerGraphqlHelpers::WALLET_ID, stripe_payment_method_id: "pm_card_visa",
                        amount: having_attributes(amount_minor: 5_000, currency: "USD"),
                        idempotency: having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "topup-key")),
      hash_including(:deadline)
    )
    expect(workflows).to have_received(:start).with(card_attempt)
  end

  it "passes core's validation errors back" do
    allow(funding_stub).to receive(:start_topup).and_raise(GRPC::InvalidArgument.new("a top-up may add at most 1000000"))

    expect(top_up(amount: "2000000").dig("data", "topUpWallet", "errors", 0)).to include("code" => "INVALID")
    expect(workflows).not_to have_received(:start)
  end

  it "asks for a retry when the workflow cannot start" do
    allow(workflows).to receive(:start).and_raise(Temporalio::Error::RPCError.new("down", code: 14, raw_grpc_status: nil))

    expect(top_up.dig("data", "topUpWallet", "errors", 0, "code")).to eq("RETRY")
  end

  it "requires a signed-in buyer" do
    expect(top_up(buyer_id: nil)["errors"].map { it.dig("extensions", "code") }).to eq(["UNAUTHENTICATED"])
  end

  describe "Query.topup" do
    let(:query) { "query($id: ID!) { topup(id: $id) { id status } }" }

    before { allow(funding_stub).to receive(:get_topup).and_return(v1::GetTopupResponse.new(topup:)) }

    it "returns the buyer's own top-up" do
      topup = run_graphql(query, variables: { "id" => "topup-1" }).dig("data", "topup")

      expect(topup).to eq("id" => "topup-1", "status" => "PENDING")
    end

    it "hides another buyer's top-up" do
      allow(funding_stub).to receive(:get_topup).and_return(v1::GetTopupResponse.new(topup: v1::Topup.new(
        id: "topup-2", wallet_id: "someone-else", amount: usd(1), status: "PENDING", payment_attempt_id: "a"
      )))

      expect(run_graphql(query, variables: { "id" => "topup-2" }).dig("data", "topup")).to be_nil
    end
  end
end
