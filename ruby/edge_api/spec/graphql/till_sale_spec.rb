# frozen_string_literal: true

require_relative "support"

RSpec.describe Mutations::OpenTillOrder do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1
  def at(seconds) = Google::Protobuf::Timestamp.new(seconds:)

  describe "Query.tillSale" do
    let(:query) do
      <<~GRAPHQL
        { tillSale(code: "k7m2xq9rtb") { code merchantName status tips lines { name quantity price { amountMinor } }
            subtotal { amountMinor } tip { amountMinor } total { amountMinor } confirmation orderId expiresAt paidAt paidWith } }
      GRAPHQL
    end

    it "shows whoever scanned it what they pay" do
      sale = v1::TillSale.new(code: "k7m2xq9rtb", merchant_name: "Kinfolk", status: :TILL_SALE_STATUS_OPENED, tips: true,
                              lines: [v1::TillLine.new(name: "Bun", quantity: 2, price: usd(350))], subtotal: usd(700),
                              total: usd(700), expires_at: at(1_796_000_900))
      allow(till_stub).to receive(:resolve_till_sale).with(having_attributes(code: "k7m2xq9rtb"), anything).and_return(sale)
      expect(run_graphql(query, buyer_id: nil).dig("data", "tillSale")).to eq(
        "code" => "k7m2xq9rtb", "merchantName" => "Kinfolk", "status" => "OPENED", "tips" => true,
        "lines" => [{ "name" => "Bun", "quantity" => 2, "price" => { "amountMinor" => "350" } }],
        "subtotal" => { "amountMinor" => "700" }, "tip" => nil, "total" => { "amountMinor" => "700" }, "confirmation" => nil,
        "orderId" => nil, "expiresAt" => Time.at(1_796_000_900).iso8601, "paidAt" => nil, "paidWith" => nil
      )
    end

    it "is null for an address that does not exist" do
      allow(till_stub).to receive(:resolve_till_sale).and_raise(GRPC::NotFound)
      expect(run_graphql(query, buyer_id: nil)).to eq("data" => { "tillSale" => nil })
    end
  end

  it "says on the receipt what a reward did" do
    sale = v1::TillSale.new(code: "k7m2xq9rtb", status: :TILL_SALE_STATUS_PAID, reward_used: usd(500), reward_earned: usd(0),
                            stamps_earned: 1)
    allow(till_stub).to receive(:resolve_till_sale).and_return(sale)
    query = '{ tillSale(code: "k7m2xq9rtb") { reward { used { amountMinor } earned { amountMinor } stampsEarned } } }'
    expect(run_graphql(query, buyer_id: nil).dig("data", "tillSale", "reward"))
      .to eq("used" => { "amountMinor" => "500" }, "earned" => { "amountMinor" => "0" }, "stampsEarned" => 1)
  end

  describe "Query.tillSaleReward" do
    let(:query) { '{ tillSaleReward(code: "k7m2xq9rtb") { usable { amountMinor } shop { stamps } } }' }

    it "is what this buyer can use on the sale" do
      reward = v1::BuyerReward.new(merchant_name: "Kinfolk", stamps: 3, credit: usd(900))
      allow(rewards_stub).to receive(:get_order_reward).and_return(v1::GetOrderRewardResponse.new(reward:, usable_minor: 700))
      expect(run_graphql(query).dig("data", "tillSaleReward"))
        .to eq("usable" => { "amountMinor" => "700" }, "shop" => { "stamps" => 3 })
      expect(rewards_stub).to have_received(:get_order_reward)
        .with(having_attributes(till_sale_code: "k7m2xq9rtb", buyer_id: BuyerGraphqlHelpers::BUYER_ID), anything)
    end

    it "is null when core cannot say" do
      allow(rewards_stub).to receive(:get_order_reward).and_raise(GRPC::NotFound)
      expect(run_graphql(query)).to eq("data" => { "tillSaleReward" => nil })
    end
  end

  def open_order
    query = 'mutation { openTillOrder(input: { code: "k7m2xq9rtb", tipMinor: "100", totalMinor: "800" }) ' \
            "{ order { id } errors { code message } } }"
    run_graphql(query, buyer_id: nil).dig("data", "openTillOrder")
  end

  it "makes the order without an account" do
    allow(till_stub).to receive(:open_till_order).and_return(v1::OpenTillOrderResponse.new(order: order_proto))
    expect(open_order).to eq("order" => { "id" => BuyerGraphqlHelpers::ORDER_ID }, "errors" => [])
    expect(till_stub).to have_received(:open_till_order)
      .with(having_attributes(code: "k7m2xq9rtb", tip_minor: 100, total_minor: 800), anything)
  end

  it "says in plain words why it cannot be paid" do
    { refused("till_sale_paid", "x") => ["NOT_PAYABLE", /already paid/],
      refused("till_sale_expired", "x") => ["NOT_PAYABLE", /new code/],
      refused("merchant_suspended", "x") => ["NOT_PAYABLE", /not taking payments/],
      GRPC::InvalidArgument.new("x") => ["INVALID", /tip/],
      GRPC::NotFound.new("x") => ["NOT_FOUND", /no sale/],
      GRPC::Unavailable.new("x") => ["RETRY", /not be charged twice/] }.each do |error, (code, message)|
      allow(till_stub).to receive(:open_till_order).and_raise(error)
      expect(open_order).to match("order" => nil, "errors" => [{ "code" => code, "message" => message }])
    end
  end
end
