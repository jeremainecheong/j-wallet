# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::VerifySignIn do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1

  let(:verify) do
    "mutation($input: VerifySignInInput!) { verifySignIn(input: $input) { token created viewer { id email } " \
      "errors { code message } } }"
  end
  let(:sign_in_id) { "1f0e2d3c-4b5a-4968-8776-a5b4c3d2e1f0" }

  def grpc_error(klass, message, code) = klass.new(message, { "error-code" => code })

  it "issues a session token for the account" do
    account = v1::BuyerAccount.new(buyer_id: BuyerGraphqlHelpers::BUYER_ID, email: "ana@example.com")
    allow(buyers_stub).to receive(:verify_sign_in).with(having_attributes(sign_in_id:, code: "123456"), anything)
                                                  .and_return(v1::VerifySignInResponse.new(account:,
                                                                                           created: true))

    payload = run_graphql(verify, variables: { "input" => { "signInId" => sign_in_id, "code" => "123 456" } }, buyer_id: nil)
              .dig("data", "verifySignIn")
    expect(payload).to include("created" => true, "errors" => [])
    expect(payload["viewer"]).to eq("id" => BuyerGraphqlHelpers::BUYER_ID, "email" => "ana@example.com")
    expect(tokens.verify(payload["token"])).to eq(BuyerGraphqlHelpers::BUYER_ID)
  end

  it "reports a wrong code and an expired one differently" do
    allow(buyers_stub).to receive(:verify_sign_in)
      .and_raise(grpc_error(GRPC::Unauthenticated, "that code is not right. 4 tries left.", "code_invalid"))
    payload = run_graphql(verify, variables: { "input" => { "signInId" => sign_in_id, "code" => "000000" } }, buyer_id: nil)
              .dig("data", "verifySignIn")
    expect(payload).to include("token" => nil, "viewer" => nil)
    expect(payload["errors"]).to eq([{ "code" => "CODE_INVALID", "message" => "That code is not right. 4 tries left." }])

    allow(buyers_stub).to receive(:verify_sign_in)
      .and_raise(grpc_error(GRPC::Unauthenticated, "this code has expired", "code_expired"))
    payload = run_graphql(verify, variables: { "input" => { "signInId" => sign_in_id, "code" => "000000" } }, buyer_id: nil)
              .dig("data", "verifySignIn")
    expect(payload["errors"].map { |e| e["code"] }).to eq(["CODE_EXPIRED"])
  end

  describe "Buyer.email" do
    let(:query) { "{ viewer { id email } }" }

    it "is the account's address, or null for a demo buyer" do
      allow(buyers_stub).to receive(:get_buyer_account)
        .and_return(v1::GetBuyerAccountResponse.new(account: v1::BuyerAccount.new(email: "ana@example.com")))
      expect(run_graphql(query).dig("data", "viewer", "email")).to eq("ana@example.com")

      allow(buyers_stub).to receive(:get_buyer_account).and_raise(GRPC::NotFound.new("no account"))
      expect(run_graphql(query).dig("data", "viewer", "email")).to be_nil
    end
  end
end
