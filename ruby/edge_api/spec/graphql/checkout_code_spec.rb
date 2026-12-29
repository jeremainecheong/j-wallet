# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::ApplyCode do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1
  def fields = "{ order { amount { amountMinor } discount { code amount { amountMinor } } } errors { code message } }"

  def apply(code = "SPRING20", **)
    query = "mutation($i: ApplyCodeInput!) { applyCode(input: $i) #{fields} }"
    run_graphql(query, variables: { "i" => { "orderId" => BuyerGraphqlHelpers::ORDER_ID, "code" => code } }, **).dig("data",
                                                                                                                     "applyCode")
  end

  it "puts a code on the order, signed in or not" do
    order = order_proto(amount: 2_000)
    order.discount_code = "SPRING20"
    order.discount_minor = 500
    allow(discounts_stub).to receive(:apply_discount).and_return(v1::ApplyDiscountResponse.new(order:))
    expect(apply).to eq("order" => { "amount" => { "amountMinor" => "2000" },
                                     "discount" => { "code" => "SPRING20", "amount" => { "amountMinor" => "500" } } },
                        "errors" => [])
    apply(buyer_id: nil)
    [BuyerGraphqlHelpers::BUYER_ID, ""].each do |buyer_id|
      expect(discounts_stub).to have_received(:apply_discount).with(having_attributes(code: "SPRING20", buyer_id:), anything)
    end
  end

  it "says in plain words why a code does not work" do
    { refused("discount_unknown", "x") => ["CODE_REFUSED", /Check it/],
      refused("discount_sign_in", "x") => ["CODE_REFUSED", /Sign in/],
      refused("order_not_payable", "x") => ["NOT_PAYABLE", /changed/], GRPC::NotFound.new("x") => ["NOT_FOUND", /not found/],
      GRPC::Unavailable.new("x") => ["RETRY", /Try again/] }.each do |error, (code, message)|
      allow(discounts_stub).to receive(:apply_discount).and_raise(error)
      expect(apply["errors"]).to contain_exactly(include("code" => code, "message" => match(message)))
    end
    expect(apply(" ")["errors"].first["code"]).to eq("CODE_REFUSED")
    expect(apply("x" * 41)["errors"].first["code"]).to eq("CODE_REFUSED")
  end

  it "takes the code off again" do
    allow(discounts_stub).to receive(:remove_discount).and_return(v1::RemoveDiscountResponse.new(order: order_proto))
    query = "mutation($i: RemoveCodeInput!) { removeCode(input: $i) #{fields} }"
    answer = run_graphql(query, variables: { "i" => { "orderId" => BuyerGraphqlHelpers::ORDER_ID } }).dig("data", "removeCode")
    expect(answer["order"]).to eq("amount" => { "amountMinor" => "2500" }, "discount" => nil)
  end
end
