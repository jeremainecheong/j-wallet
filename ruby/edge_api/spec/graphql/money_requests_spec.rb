# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe MoneyRequests do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:buyer) { BuyerGraphqlHelpers::BUYER_ID }
  let(:now) { Google::Protobuf::Timestamp.new(seconds: 1_798_500_000) }
  let(:request) do
    v1::MoneyRequest.new(id: "r-1", amount: usd(1_500), total: usd(4_500), note: "Taxi", requester_id: "b-2", known: true,
                         requester_email: "maya@example.com", status: :MONEY_REQUEST_STATUS_OPEN,
                         created_at: now, expires_at: now, payer_hint: "in•••@example.com", for_viewer: true)
  end
  let(:ask) do
    share = v1::AskShare.new(id: "r-9", email: "theo@example.com", amount: usd(1_500), status: :MONEY_REQUEST_STATUS_OPEN,
                             expires_at: now)
    v1::Ask.new(id: "a-1", total: usd(4_500), own_share: usd(3_000), created_at: now, shares: [share])
  end

  def mutate(name, type, input, fields)
    run_graphql("mutation($input: #{type}!) { #{name}(input: $input) { #{fields} errors { code message } } }",
                variables: { "input" => input }).dig("data", name)
  end

  def pay
    mutate("payMoneyRequest", "PayMoneyRequestInput", { "id" => "r-1", "idempotencyKey" => "k-1" }, "transferId wallet { id }")
  end

  it "lists what waits for the buyer and what they asked for" do
    allow(money_requests_stub).to receive(:list_incoming).with(having_attributes(buyer_id: buyer), anything)
                                                         .and_return(v1::ListIncomingResponse.new(requests: [request]))
    allow(money_requests_stub).to receive(:list_asks).with(having_attributes(requester_id: buyer, limit: 5), anything)
                                                     .and_return(v1::ListAsksResponse.new(asks: [ask]))
    viewer = run_graphql("{ viewer { moneyRequests { id note merchantName status known } moneyAsks(first: 5) " \
                         "{ nextCursor entries { id shares { email status remindFrom } } } } }").dig("data", "viewer")
    expect(viewer["moneyRequests"]).to eq([{ "id" => "r-1", "note" => "Taxi", "merchantName" => nil, "status" => "OPEN",
                                             "known" => true }])
    expect(viewer["moneyAsks"]).to eq("nextCursor" => nil, "entries" => [{
                                        "id" => "a-1",
                                        "shares" => [{ "email" => "theo@example.com", "status" => "OPEN", "remindFrom" => nil }]
                                      }])
  end

  it "shows a request to whoever has its link, signed in or not" do
    allow(money_requests_stub).to receive(:get_money_request).with(having_attributes(id: "r-1", viewer_id: ""), anything)
                                                             .and_return(v1::MoneyRequestResponse.new(request:))
    query = "query($id: ID!) { moneyRequest(id: $id) { payerHint amount { amountMinor } } }"
    expect(run_graphql(query, variables: { "id" => "r-1" }, buyer_id: nil).dig("data", "moneyRequest"))
      .to eq("payerHint" => "in•••@example.com", "amount" => { "amountMinor" => "1500" })
    allow(money_requests_stub).to receive(:get_money_request).and_raise(GRPC::NotFound)
    expect(run_graphql(query, variables: { "id" => "x" }).dig("data", "moneyRequest")).to be_nil
  end

  it "passes the shares to core as they were given" do
    wanted = having_attributes(requester_id: buyer, total: usd(4_500), own_share_minor: 3_000, note: "Taxi",
                               shares: [v1::ShareInput.new(email: "theo@example.com", amount_minor: 1_500)])
    allow(money_requests_stub).to receive(:create_ask).with(wanted, anything).and_return(v1::AskResponse.new(ask:))
    input = { "totalMinor" => "4500", "ownShareMinor" => "3000", "note" => "Taxi", "idempotencyKey" => "k",
              "shares" => [{ "email" => "theo@example.com", "amountMinor" => "1500" }] }
    expect(mutate("requestMoney", "RequestMoneyInput", input, "ask { id }")).to eq("ask" => { "id" => "a-1" }, "errors" => [])
  end

  it "pays and answers with the new balance" do
    stub_wallet(balance: 500)
    allow(money_requests_stub).to receive_messages(pay_money_request: v1::PayMoneyRequestResponse.new(transfer_id: "t-1"),
                                                   get_money_request: v1::MoneyRequestResponse.new(request:))
    expect(pay).to eq("transferId" => "t-1", "wallet" => { "id" => BuyerGraphqlHelpers::WALLET_ID }, "errors" => [])
  end

  it "says why a request cannot be paid" do
    { refused("insufficient_funds", "insufficient funds") => "INSUFFICIENT_FUNDS",
      refused("request_closed", "This request has expired") => "NOT_PAYABLE",
      refused("verification_required", "Add your name and country") => "VERIFICATION_REQUIRED",
      GRPC::NotFound.new("request not found", { "error-code" => "resource_missing" }) => "NOT_FOUND",
      GRPC::DeadlineExceeded.new("slow") => "RETRY" }.each do |error, code|
      allow(money_requests_stub).to receive(:pay_money_request).and_raise(error)
      expect(pay).to include("transferId" => nil, "errors" => [include("code" => code)])
    end
  end

  it "declines without a sign-in" do
    allow(money_requests_stub).to receive(:decline_money_request).with(having_attributes(id: "r-1", block: true), anything)
                                                                 .and_return(v1::MoneyRequestResponse.new(request:))
    result = run_graphql('mutation { declineMoneyRequest(input: { id: "r-1", block: true }) { request { id } errors { code } } }',
                         buyer_id: nil)
    expect(result.dig("data", "declineMoneyRequest")).to eq("request" => { "id" => "r-1" }, "errors" => [])
  end

  it "reminds, closes and unblocks as the signed-in buyer" do
    allow(money_requests_stub).to receive(:remind_money_request).with(having_attributes(requester_id: buyer), anything)
                                                                .and_raise(refused("reminder_too_soon", "One a day"))
    allow(money_requests_stub).to receive(:close_money_requests)
      .with(having_attributes(requester_id: buyer, ask_id: "a-1", request_id: "", settled: true), anything)
      .and_return(v1::AskResponse.new(ask:))
    allow(money_requests_stub).to receive(:unblock_requester).with(having_attributes(buyer_id: buyer), anything)
                                                             .and_return(v1::ListBlockedRequestersResponse.new)
    expect(mutate("remindMoneyRequest", "RemindMoneyRequestInput", { "id" => "r-9" }, "ask { id }")["errors"])
      .to eq([{ "code" => "RATE_LIMITED", "message" => "One a day" }])
    closed = mutate("closeMoneyRequests", "CloseMoneyRequestsInput", { "askId" => "a-1", "paidAnotherWay" => true }, "ask { id }")
    expect(closed["errors"]).to be_empty
    expect(mutate("unblockRequester", "UnblockRequesterInput", { "requesterId" => "b-2" }, "blockedRequesters { id }"))
      .to eq("blockedRequesters" => [], "errors" => [])
  end

  it "wants a sign-in for everything but reading and declining" do
    query = 'mutation { payMoneyRequest(input: { id: "r-1", idempotencyKey: "k" }) { transferId } }'
    expect(run_graphql(query, buyer_id: nil).dig("errors", 0, "extensions", "code")).to eq("UNAUTHENTICATED")
  end
end
