# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Types::QueryType, "#checkout" do
  include BuyerGraphqlHelpers

  let(:query) do
    <<~GRAPHQL
      query($orderId: ID!) {
        viewer { id }
        checkout(orderId: $orderId) {
          order { id merchantReference status intent amount { amountMinor currency } }
          fundingOptions {
            kind walletId enabled disabledReason available { amountMinor currency }
            walletAmount { amountMinor } cardAmount { amountMinor }
          }
        }
      }
    GRAPHQL
  end

  def wallet_option
    run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID }).dig("data", "checkout", "fundingOptions", 0)
  end

  it "returns the order and a wallet option the balance covers" do
    stub_order
    stub_wallet(balance: 10_000)

    data = run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID }).fetch("data")

    expect(data["viewer"]).to eq("id" => BuyerGraphqlHelpers::BUYER_ID)
    expect(data.dig("checkout", "order")).to include(
      "status" => "CREATED", "intent" => "CAPTURE", "merchantReference" => "INV-7",
      "amount" => { "amountMinor" => "2500", "currency" => "USD" }
    )
    wallet, card = data.dig("checkout", "fundingOptions")
    expect(wallet).to include("kind" => "WALLET", "walletId" => BuyerGraphqlHelpers::WALLET_ID, "enabled" => true,
                              "available" => { "amountMinor" => "10000", "currency" => "USD" })
    expect(card).to include("kind" => "CARD", "enabled" => true, "disabledReason" => nil)
  end

  it "disables the wallet when the balance is short" do
    stub_order
    stub_wallet(balance: 2_499)

    wallet = wallet_option

    expect(wallet).to include("enabled" => false, "disabledReason" => "Your balance does not cover this order")
  end

  it "offers a split when the balance covers part of the order" do
    stub_order
    stub_wallet(balance: 1_000)

    split = run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID })
            .dig("data", "checkout", "fundingOptions", 2)

    expect(split).to include("kind" => "SPLIT", "enabled" => true, "walletAmount" => { "amountMinor" => "1000" },
                             "cardAmount" => { "amountMinor" => "1500" })
  end

  it "leaves the card enough to charge when the balance almost covers the order" do
    stub_order
    stub_wallet(balance: 2_490)

    split = run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID })
            .dig("data", "checkout", "fundingOptions", 2)

    expect(split).to include("enabled" => true, "walletAmount" => { "amountMinor" => "2450" },
                             "cardAmount" => { "amountMinor" => "50" })
  end

  it "offers neither a card nor a split for an order too small for a card" do
    stub_order(order_proto(amount: 49))
    stub_wallet(balance: 20)

    options = run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID })
              .dig("data", "checkout", "fundingOptions")

    expect(options.map { it.values_at("kind", "enabled", "disabledReason") }).to eq(
      [["WALLET", false, "Your balance does not cover this order"],
       ["CARD", false, "This order is too small for a card"],
       ["SPLIT", false, "This order is too small for a card"]]
    )
  end

  it "does not offer a split when the balance is empty or covers the order" do
    stub_order
    [[0, "Your J-Wallet balance is empty"], [2_500, "Your balance covers this order"]].each do |balance, reason|
      stub_wallet(balance:)
      split = run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID })
              .dig("data", "checkout", "fundingOptions", 2)
      expect(split).to include("enabled" => false, "disabledReason" => reason, "walletAmount" => nil)
    end
  end

  it "disables the wallet for an order that is not payable" do
    stub_order(order_proto(status: :ORDER_STATUS_COMPLETED))
    stub_wallet(balance: 10_000)

    wallet = wallet_option

    expect(wallet).to include("enabled" => false, "disabledReason" => "This order cannot be paid")
  end

  it "offers only the card for an AUTHORIZE order" do
    stub_order(order_proto(intent: :ORDER_INTENT_AUTHORIZE))
    stub_wallet(balance: 10_000)

    wallet, card = run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID })
                   .dig("data", "checkout", "fundingOptions")

    expect(wallet).to include("enabled" => false, "disabledReason" => "This order needs a card")
    expect(card).to include("enabled" => true)
  end

  it "counts the shop's reward towards what the balance has to cover" do
    stub_order
    stub_wallet(balance: 2_100)
    allow(rewards_stub).to receive(:get_order_reward).and_return(shop_reward(usable: 450))

    result = run_graphql(<<~GRAPHQL, variables: { "id" => BuyerGraphqlHelpers::ORDER_ID }).fetch("data")
      query($id: ID!) {
        checkout(orderId: $id) { fundingOptions { kind enabled } }
        orderReward(orderId: $id) {
          usable { amountMinor }
          shop { merchantName stamps visits credit { amountMinor } program { kind every percentBps rewardAmount { amountMinor } } }
        }
      }
    GRAPHQL

    expect(result.dig("checkout", "fundingOptions")).to eq([{ "kind" => "WALLET", "enabled" => true },
                                                            { "kind" => "CARD", "enabled" => true },
                                                            { "kind" => "SPLIT", "enabled" => false }])
    expect(result["orderReward"]).to eq(
      "usable" => { "amountMinor" => "450" },
      "shop" => { "merchantName" => "Corner Shop", "stamps" => 0, "visits" => 3, "credit" => { "amountMinor" => "450" },
                  "program" => { "kind" => "STAMPS", "every" => 10, "percentBps" => nil,
                                 "rewardAmount" => { "amountMinor" => "450" } } }
    )
    expect(rewards_stub).to have_received(:get_order_reward).once
  end

  it "goes on without rewards when core cannot say" do
    stub_order
    stub_wallet(balance: 10_000)
    allow(rewards_stub).to receive(:get_order_reward).and_raise(GRPC::Unavailable)
    expect(wallet_option).to include("enabled" => true)
  end

  it "returns null for an unknown order" do
    allow(orders_stub).to receive(:get_order).and_raise(GRPC::NotFound.new("order not found"))

    result = run_graphql(query, variables: { "orderId" => "missing" })

    expect(result["errors"]).to be_nil
    expect(result.dig("data", "checkout")).to be_nil
  end

  it "requires a signed-in buyer" do
    result = run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID }, buyer_id: nil)

    expect(result.dig("data", "viewer")).to be_nil
    expect(result["errors"].map { |e| e.dig("extensions", "code") }).to eq(["UNAUTHENTICATED"])
  end

  it "reports core being unavailable as retryable" do
    allow(orders_stub).to receive(:get_order).and_raise(GRPC::Unavailable.new("down"))

    result = run_graphql(query, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID })

    expect(result["errors"].map { |e| e.dig("extensions", "code") }).to eq(["RETRY"])
  end
end
