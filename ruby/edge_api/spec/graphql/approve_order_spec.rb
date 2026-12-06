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
          errors { code message }
        }
      }
    GRAPHQL
  end

  def approve(funding_kind: "WALLET", key: "attempt-1", payment_method: nil, **)
    input = { "orderId" => BuyerGraphqlHelpers::ORDER_ID, "fundingKind" => funding_kind, "idempotencyKey" => key }
    input["stripePaymentMethodId"] = payment_method if payment_method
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
      "errors" => []
    )
    expect(orders_stub).to have_received(:pay_with_wallet).with(
      having_attributes(order_id: BuyerGraphqlHelpers::ORDER_ID, wallet_id: BuyerGraphqlHelpers::WALLET_ID,
                        idempotency: having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}", key: "attempt-1")),
      hash_including(:deadline)
    )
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
        having_attributes(order_id: BuyerGraphqlHelpers::ORDER_ID, stripe_payment_method_id: "pm_card_visa",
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

      expect(approve(funding_kind: "CARD", payment_method: "pm_card_visa").dig("data", "approveOrder", "errors", 0, "code"))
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
