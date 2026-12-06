# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Types::QueryType, "#order_preview" do
  include BuyerGraphqlHelpers

  let(:query) do
    "query($orderId: ID!) { orderPreview(orderId: $orderId) { id status merchantName merchantReference amount { amountMinor } } }"
  end

  it "shows the amount and merchant before sign-in" do
    order = order_proto
    order.merchant_name = "Corner Shop"
    stub_order(order)

    preview = run_graphql(query, buyer_id: nil, variables: { "orderId" => BuyerGraphqlHelpers::ORDER_ID }).dig("data",
                                                                                                               "orderPreview")
    expect(preview).to include("merchantName" => "Corner Shop", "merchantReference" => "INV-7", "status" => "CREATED",
                               "amount" => { "amountMinor" => "2500" })
  end

  it "is null for an unknown order" do
    allow(orders_stub).to receive(:get_order).and_raise(GRPC::NotFound)
    expect(run_graphql(query, buyer_id: nil, variables: { "orderId" => "nope" }).dig("data", "orderPreview")).to be_nil
  end
end
