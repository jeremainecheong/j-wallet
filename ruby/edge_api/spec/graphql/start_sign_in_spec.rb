# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Mutations::StartSignIn do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1

  let(:start) do
    "mutation($input: StartSignInInput!) { startSignIn(input: $input) { signInId existingAccount expiresAt devCode " \
      "errors { code message } } }"
  end
  let(:sign_in_id) { "1f0e2d3c-4b5a-4968-8776-a5b4c3d2e1f0" }

  def grpc_error(klass, message, code) = klass.new(message, { "error-code" => code })

  before do
    response = v1::StartSignInResponse.new(sign_in_id:, code: "123456", existing_account: true, expires_at_unix: 1_900_000_000)
    allow(buyers_stub).to receive(:start_sign_in).with(having_attributes(email: "ana@example.com"), anything).and_return(response)
  end

  it "hides the code unless the server shows sandbox codes" do
    payload = run_graphql(start, variables: { "input" => { "email" => "ana@example.com" } }, buyer_id: nil)
              .dig("data", "startSignIn")
    expect(payload).to include("signInId" => sign_in_id, "existingAccount" => false, "devCode" => nil, "errors" => [])
  end

  it "returns the code in sandbox mode" do
    payload = run_graphql(start, variables: { "input" => { "email" => "ana@example.com" } }, buyer_id: nil,
                                 show_sign_in_codes: true).dig("data", "startSignIn")
    expect(payload["devCode"]).to eq("123456")
  end

  it "maps core's refusals" do
    allow(buyers_stub).to receive(:start_sign_in).and_raise(grpc_error(GRPC::ResourceExhausted, "slow down", "too_many_codes"))
    payload = run_graphql(start, variables: { "input" => { "email" => "x@example.com" } }, buyer_id: nil)
              .dig("data", "startSignIn")
    expect(payload["errors"].map { |e| e["code"] }).to eq(["RATE_LIMITED"])

    allow(buyers_stub).to receive(:start_sign_in).and_raise(grpc_error(GRPC::InvalidArgument, "bad", "parameter_invalid"))
    payload = run_graphql(start, variables: { "input" => { "email" => "x" } }, buyer_id: nil).dig("data", "startSignIn")
    expect(payload["errors"].map { |e| e["code"] }).to eq(["INVALID"])
  end
end
