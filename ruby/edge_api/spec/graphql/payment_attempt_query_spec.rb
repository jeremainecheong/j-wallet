# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Types::QueryType, "#payment_attempt" do
  include BuyerGraphqlHelpers

  let(:query) { "query($id: ID!) { paymentAttempt(id: $id) { id orderId status clientSecret failureMessage } }" }

  def attempt_for(attempt)
    allow(card_payments_stub).to receive(:get_card_payment)
      .and_return(Jwallet::Core::V1::GetCardPaymentResponse.new(attempt:))
    run_graphql(query, variables: { "id" => BuyerGraphqlHelpers::ATTEMPT_ID }).dig("data", "paymentAttempt")
  end

  it "returns the attempt's status" do
    expect(attempt_for(attempt_proto(status: :CARD_PAYMENT_STATUS_CAPTURED)))
      .to include("id" => BuyerGraphqlHelpers::ATTEMPT_ID, "status" => "CAPTURED", "clientSecret" => nil)
  end

  it "exposes the client secret only while 3-D Secure is needed" do
    expect(attempt_for(attempt_proto(status: :CARD_PAYMENT_STATUS_REQUIRES_ACTION, client_secret: "pi_1_secret_2")))
      .to include("status" => "REQUIRES_ACTION", "clientSecret" => "pi_1_secret_2")
    expect(attempt_for(attempt_proto(status: :CARD_PAYMENT_STATUS_DECLINED, client_secret: "pi_1_secret_2")))
      .to include("clientSecret" => nil)
  end

  it "hides another buyer's attempt, client secret and all" do
    other = attempt_proto(status: :CARD_PAYMENT_STATUS_REQUIRES_ACTION, client_secret: "pi_1_secret_2",
                          buyer_id: "0a0a0a0a-0000-4000-8000-000000000000")
    expect(attempt_for(other)).to be_nil
  end

  it "hides a merchant API payment, which has no buyer" do
    expect(attempt_for(attempt_proto(buyer_id: ""))).to be_nil
  end

  it "shows a top-up of the buyer's own wallet, and no one else's" do
    stub_wallet(balance: 0)
    own = attempt_proto(buyer_id: "", kind: "TOPUP", order_id: "", wallet_id: BuyerGraphqlHelpers::WALLET_ID)
    expect(attempt_for(own)).to include("id" => BuyerGraphqlHelpers::ATTEMPT_ID)
    other = attempt_proto(buyer_id: "", kind: "TOPUP", order_id: "", wallet_id: "0b0b0b0b-0000-4000-8000-000000000000")
    expect(attempt_for(other)).to be_nil
  end

  it "returns null for an unknown attempt" do
    allow(card_payments_stub).to receive(:get_card_payment).and_raise(GRPC::NotFound.new("no attempt"))

    expect(run_graphql(query, variables: { "id" => "nope" })).to eq("data" => { "paymentAttempt" => nil })
  end
end
