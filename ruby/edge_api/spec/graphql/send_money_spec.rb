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

  def tier(name)
    allow(identity_stub).to receive(:get_buyer_identity).and_return(PB::BuyerIdentity.new(buyer_id: BuyerGraphqlHelpers::BUYER_ID,
                                                                                          tier: name))
  end

  def send_to_email(email, key)
    input = { "toEmail" => email, "amountMinor" => "100", "idempotencyKey" => key }
    run_graphql(mutation, variables: { "input" => input }).dig("data", "sendMoney")
  end

  before do
    Rails.cache.clear
    tier("BASIC")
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

  it "sends to the account with an email" do
    allow(buyers_stub).to receive(:find_buyer_by_email).with(having_attributes(email: "Bob@Example.com"), anything)
                                                       .and_return(PB::GetBuyerAccountResponse.new(
                                                                     account: PB::BuyerAccount.new(buyer_id: recipient)
                                                                   ))
    allow(wallet_stub).to receive(:transfer).with(having_attributes(to_wallet_id: recipient_wallet), anything)
                                            .and_return(PB::TransferResponse.new(transfer_id: "t-2"))
    result = run_graphql(mutation, variables: { "input" => { "toEmail" => "Bob@Example.com", "amountMinor" => "100",
                                                             "idempotencyKey" => "send-2" } }).dig("data", "sendMoney")
    expect(result).to include("transferId" => "t-2", "errors" => [])
  end

  it "says when nobody has the email, and refuses an email plus an id" do
    allow(buyers_stub).to receive(:find_buyer_by_email).and_raise(GRPC::NotFound.new("no account"))
    input = { "toEmail" => "nobody@example.com", "amountMinor" => "100", "idempotencyKey" => "send-3" }
    error = run_graphql(mutation, variables: { "input" => input }).dig("data", "sendMoney", "errors", 0)
    expect(error).to eq("code" => "NOT_FOUND", "message" => "Nobody has a jwallet account with that email yet")

    both = run_graphql(mutation, variables: { "input" => input.merge("toBuyerId" => recipient) })
    expect(both.dig("data", "sendMoney", "errors", 0, "code")).to eq("INVALID")
  end

  it "never looks up an email for a buyer who may not send" do
    tier("UNVERIFIED")
    allow(buyers_stub).to receive(:find_buyer_by_email)
    expect(send_to_email("bob@example.com", "send-5").dig("errors", 0, "code")).to eq("VERIFICATION_REQUIRED")
    expect(buyers_stub).not_to have_received(:find_buyer_by_email)
  end

  it "stops finding people by email after ten wrong addresses a day, but still sends by id" do
    allow(buyers_stub).to receive(:find_buyer_by_email).and_raise(GRPC::NotFound.new("no account"))
    10.times { |i| expect(send_to_email("nobody#{i}@example.com", "miss-#{i}").dig("errors", 0, "code")).to eq("NOT_FOUND") }

    # Now a real address gets the same answer as a wrong one would.
    allow(buyers_stub).to receive(:find_buyer_by_email)
      .and_return(PB::GetBuyerAccountResponse.new(account: PB::BuyerAccount.new(buyer_id: recipient)))
    expect(send_to_email("bob@example.com", "send-6").dig("errors", 0)).to include("code" => "RATE_LIMITED")

    allow(wallet_stub).to receive(:transfer).and_return(PB::TransferResponse.new(transfer_id: "t-3"))
    expect(send_money(key: "send-7")).to include("transferId" => "t-3")
  end

  it "passes on what a fraud check says, in core's words" do
    shown_as = { "under_review" => "UNDER_REVIEW", "stopped_for_safety" => "STOPPED", "check_unavailable" => "TRY_LATER" }
    shown_as.each do |code, shown|
      refusal = GRPC::FailedPrecondition.new("Words for people.", { "error-code" => code })
      allow(wallet_stub).to receive(:transfer).and_raise(refusal)
      expect(send_money(key: code)["errors"]).to eq([{ "code" => shown, "message" => "Words for people." }])
    end
  end

  it "needs a recipient" do
    input = { "amountMinor" => "100", "idempotencyKey" => "send-4" }
    expect(run_graphql(mutation, variables: { "input" => input }).dig("data", "sendMoney", "errors", 0, "code")).to eq("INVALID")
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
