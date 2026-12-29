# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe "Paying with money paid ahead" do # rubocop:disable RSpec/DescribeClass
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:covered) { order_proto(prepaid_minor: 2_500) }

  def order_id = BuyerGraphqlHelpers::ORDER_ID

  def planned(order) = allow(prepaid_stub).to receive(:use_prepaid).and_return(v1::UsePrepaidResponse.new(order:))

  describe "at checkout" do
    it "says what the buyer has at the shop, with one question to core" do
      stub_order(order_proto(prepaid_minor: 2_000))
      stub_wallet(balance: 600)
      allow(rewards_stub).to receive(:get_order_reward).and_return(v1::GetOrderRewardResponse.new(prepaid: usd(2_000)))
      data = run_graphql(<<~GRAPHQL, variables: { "id" => order_id })["data"]
        query($id: ID!) {
          checkout(orderId: $id) {
            order { amount { amountMinor } prepaid { amountMinor } due { amountMinor } prepaidKind }
            fundingOptions { kind enabled }
          }
          orderReward(orderId: $id) { usable { amountMinor } }
          orderPrepaid(orderId: $id) { amountMinor }
        }
      GRAPHQL
      expect(data).to include("orderReward" => nil, "orderPrepaid" => { "amountMinor" => "2000" })
      expect(data["checkout"]).to include(
        "order" => { "amount" => { "amountMinor" => "2500" }, "prepaid" => { "amountMinor" => "2000" },
                     "due" => { "amountMinor" => "500" }, "prepaidKind" => nil },
        "fundingOptions" => include({ "kind" => "WALLET", "enabled" => true })
      )
      expect(rewards_stub).to have_received(:get_order_reward).once
    end
  end

  describe "with a balance or a card for the rest" do
    let(:mutation) do
      <<~GRAPHQL
        mutation($input: ApproveOrderInput!) {
          approveOrder(input: $input) { payment { amount { amountMinor } } order { due { amountMinor } } errors { code } }
        }
      GRAPHQL
    end

    def approve(**input)
      input = { "orderId" => order_id, "fundingKind" => "WALLET", "idempotencyKey" => "k" }.merge(input.transform_keys(&:to_s))
      run_graphql(mutation, variables: { "input" => input }).dig("data", "approveOrder")
    end

    before { stub_wallet(balance: 10_000) }

    it "puts it on the order first and pays what is left" do
      stub_order
      part = order_proto(prepaid_minor: 2_000)
      planned(part)
      allow(orders_stub).to receive(:pay_with_wallet).with(having_attributes(expected_minor: 500), anything)
                                                     .and_return(v1::PayWithWalletResponse.new(payment_id: "p", order: part))
      expect(approve(usePrepaid: true, expectedMinor: "500"))
        .to eq("payment" => { "amount" => { "amountMinor" => "500" } }, "order" => { "due" => { "amountMinor" => "500" } },
               "errors" => [])
      expect(prepaid_stub).to have_received(:use_prepaid)
        .with(having_attributes(order_id:, buyer_id: BuyerGraphqlHelpers::BUYER_ID, use: true), anything)
    end

    it "splits only what is left between the balance and the card" do
      stub_order
      stub_wallet(balance: 300)
      planned(order_proto(prepaid_minor: 1_500))
      allow(funding_stub).to receive(:approve_funding_plan)
      allow(funding_stub).to receive(:execute_funding_plan).and_raise(GRPC::Unavailable)
      expect(approve(fundingKind: "SPLIT", usePrepaid: true, expectedMinor: "1000", stripePaymentMethodId: "pm")["errors"])
        .to eq([{ "code" => "RETRY" }])
      expect(funding_stub).to have_received(:approve_funding_plan)
        .with(having_attributes(wallet_amount_minor: 300, card_amount_minor: 700), anything)
    end

    it "takes off what someone put there before, unless this buyer uses theirs" do
      stub_order(order_proto(prepaid_minor: 2_000))
      planned(order_proto)
      allow(orders_stub).to receive(:pay_with_wallet).and_return(v1::PayWithWalletResponse.new(payment_id: "p",
                                                                                               order: order_proto))
      expect(approve["errors"]).to be_empty
      expect(prepaid_stub).to have_received(:use_prepaid).with(having_attributes(use: false), anything)
    end

    it "pays nothing when core cannot say what the order takes" do
      stub_order(order_proto(prepaid_minor: 2_000))
      allow(prepaid_stub).to receive(:use_prepaid).and_raise(GRPC::Unavailable)
      expect(approve["errors"]).to eq([{ "code" => "RETRY" }])
    end

    it "shows what is left to pay when some was spent elsewhere meanwhile" do
      stub_order
      planned(order_proto(prepaid_minor: 1_000))
      allow(orders_stub).to receive(:pay_with_wallet).and_raise(refused("prepaid_gone", "gone"))
      expect(approve(usePrepaid: true))
        .to include("errors" => [{ "code" => "PREPAID_CHANGED" }], "order" => { "due" => { "amountMinor" => "1500" } })
    end
  end

  describe "alone" do
    def pay(expected: 2_500, email: nil, buyer_id: BuyerGraphqlHelpers::BUYER_ID)
      query = <<~GRAPHQL
        mutation($expected: BigInt!, $email: String) {
          payWithPrepaid(input: { orderId: "#{order_id}", expectedMinor: $expected, receiptEmail: $email, idempotencyKey: "k" }) {
            order { status } paymentId errors { code }
          }
        }
      GRAPHQL
      run_graphql(query, buyer_id:, variables: { expected: expected.to_s, email: }).dig("data", "payWithPrepaid")
    end

    before do
      stub_order
      planned(covered)
      paid = order_proto(status: :ORDER_STATUS_COMPLETED, prepaid_minor: 2_500)
      allow(prepaid_stub).to receive(:pay_with_prepaid).and_return(v1::PayWithPrepaidResponse.new(payment_id: "p", order: paid))
    end

    it "pays an order it covers, signed in or not" do
      expect(pay).to eq("order" => { "status" => "COMPLETED" }, "paymentId" => "p", "errors" => [])
      expect(pay(buyer_id: nil, email: " ana@example.com ")["errors"]).to be_empty
      expect(prepaid_stub).to have_received(:pay_with_prepaid).with(
        having_attributes(buyer_id: BuyerGraphqlHelpers::BUYER_ID, expected_minor: 2_500,
                          idempotency: having_attributes(actor: "buyer:#{BuyerGraphqlHelpers::BUYER_ID}")), anything
      )
      expect(prepaid_stub).to have_received(:pay_with_prepaid).with(
        having_attributes(buyer_id: "", receipt_email: "ana@example.com",
                          idempotency: having_attributes(actor: "guest:#{order_id}")), anything
      )
    end

    it "takes nothing when it does not cover the price that was shown" do
      planned(order_proto(prepaid_minor: 1_000))
      expect(pay["errors"]).to eq([{ "code" => "PREPAID_CHANGED" }])
      planned(covered)
      expect(pay(expected: 2_000)["errors"]).to eq([{ "code" => "PREPAID_CHANGED" }])
      expect(prepaid_stub).not_to have_received(:pay_with_prepaid)
    end

    it "asks for another receipt address when core refuses it" do
      allow(prepaid_stub).to receive(:pay_with_prepaid).and_raise(GRPC::InvalidArgument.new("receipt_email is not an address"))
      expect(pay(email: "x")["errors"]).to eq([{ "code" => "INVALID" }])
    end
  end
end
