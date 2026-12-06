# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::SendMoney do
  include BuyerGraphqlHelpers

  let(:recipient) { "1f2e3d4c-5b6a-4978-8a9b-0c1d2e3f4a5b" }
  let(:recipient_wallet) { "2a3b4c5d-6e7f-4a8b-9c0d-1e2f3a4b5c6d" }
  let(:mutation) do
    <<~GRAPHQL
      mutation($input: SendMoneyInput!) {
        sendMoney(input: $input) { transferId wallet { available { amountMinor } } errors { code message } }
      }
    GRAPHQL
  end

  def send_money(to: recipient, amount: "1500", key: "send-1")
    input = { "toBuyerId" => to, "amountMinor" => amount, "idempotencyKey" => key }
    run_graphql(mutation, variables: { "input" => input }).dig("data", "sendMoney")
  end

  before do
    stub_wallet(balance: 3_500)
    allow(wallet_stub).to receive(:open_wallet).with(having_attributes(owner_id: recipient), anything)
                                               .and_return(PB::OpenWalletResponse.new(wallet_id: recipient_wallet))
  end

  it "transfers between the two buyers' wallets" do
    moved = having_attributes(from_wallet_id: BuyerGraphqlHelpers::WALLET_ID, to_wallet_id: recipient_wallet, amount: usd(1_500))
    allow(wallet_stub).to receive(:transfer).with(moved, anything).and_return(PB::TransferResponse.new(transfer_id: "t-1"))
    expect(send_money).to eq("transferId" => "t-1", "wallet" => { "available" => { "amountMinor" => "3500" } }, "errors" => [])
  end

  it "refuses sending to yourself or to a malformed id" do
    expect(send_money(to: BuyerGraphqlHelpers::BUYER_ID.upcase).dig("errors", 0, "message")).to include("yourself")
    expect(send_money(to: "bob").dig("errors", 0, "code")).to eq("INVALID")
  end

  it "reports insufficient funds" do
    allow(wallet_stub).to receive(:transfer).and_raise(GRPC::FailedPrecondition.new("insufficient funds"))
    expect(send_money.dig("errors", 0, "code")).to eq("INSUFFICIENT_FUNDS")
  end

  it "asks an unverified buyer to verify, and passes on limit refusals in core's words" do
    allow(wallet_stub).to receive(:transfer).and_raise(refused("verification_required", "Add your name and country"))
    expect(send_money.dig("errors", 0)).to eq("code" => "VERIFICATION_REQUIRED", "message" => "Add your name and country")

    allow(wallet_stub).to receive(:transfer).and_raise(refused("send_limit_exceeded", "BASIC buyers may send USD 1000.00"))
    expect(send_money.dig("errors", 0)).to eq("code" => "LIMIT_EXCEEDED", "message" => "BASIC buyers may send USD 1000.00")
  end

  it "reports a reused idempotency key as invalid" do
    allow(wallet_stub).to receive(:transfer).and_raise(GRPC::InvalidArgument.new("idempotency key reused"))
    error = { "code" => "INVALID", "message" => "idempotency key reused" }
    expect(send_money).to include("transferId" => nil, "errors" => [error])
  end
end
