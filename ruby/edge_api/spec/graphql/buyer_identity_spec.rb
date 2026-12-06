# frozen_string_literal: true

require "rails_helper"
require_relative "support"

RSpec.describe Types::BuyerIdentityType do
  include BuyerGraphqlHelpers

  let(:v1) { Jwallet::Core::V1 }
  let(:buyer) { BuyerGraphqlHelpers::BUYER_ID }
  let(:fields) do
    "tier nextAction restrictedProducts profile { firstName lastName country } " \
      "limits { maxBalanceMinor topupWindowMinor sendWindowMinor maxSendMinor windowDays } " \
      "verification { id status lastErrorCode current }"
  end

  def identity_proto(tier: "BASIC", next_action: "verify_identity", **)
    limits = if tier == "VERIFIED"
               v1::WalletLimits.new(topup_window_minor: 50_000_00, max_send_minor: 10_000_00, window_days: 30)
             else
               v1::WalletLimits.new(max_balance_minor: 2_000_00, topup_window_minor: 2_000_00, send_window_minor: 1_000_00,
                                    max_send_minor: 500_00, window_days: 30)
             end
    v1::BuyerIdentity.new(buyer_id: buyer, tier:, next_action:, limits:,
                          profile: v1::BuyerProfile.new(first_name: "Ada", last_name: "Lovelace", country: "GB", version: 1),
                          **)
  end

  it "shows the signed-in buyer's tier, limits and latest check" do
    check = v1::VerificationCheck.new(check_id: "c-1", status: "REQUIRES_INPUT", last_error_code: "document_expired",
                                      current: true, provider: "stripe_identity")
    restrictions = [v1::BuyerRestriction.new(product: "top_up", lifted: false),
                    v1::BuyerRestriction.new(product: "send_money", lifted: true)]
    allow(identity_stub).to receive(:get_buyer_identity).with(having_attributes(buyer_id: buyer), anything)
                                                        .and_return(identity_proto(verification: check, restrictions:))

    identity = run_graphql("{ viewer { identity { #{fields} } } }").dig("data", "viewer", "identity")

    expect(identity).to eq(
      "tier" => "BASIC", "nextAction" => "VERIFY_IDENTITY", "restrictedProducts" => ["top_up"],
      "profile" => { "firstName" => "Ada", "lastName" => "Lovelace", "country" => "GB" },
      "limits" => { "maxBalanceMinor" => "200000", "topupWindowMinor" => "200000", "sendWindowMinor" => "100000",
                    "maxSendMinor" => "50000", "windowDays" => 30 },
      "verification" => { "id" => "c-1", "status" => "REQUIRES_INPUT", "lastErrorCode" => "document_expired",
                          "current" => true }
    )
  end

  it "shows unset limits as null" do
    allow(identity_stub).to receive(:get_buyer_identity).and_return(identity_proto(tier: "VERIFIED", next_action: "none"))
    limits = run_graphql("{ viewer { identity { limits { maxBalanceMinor sendWindowMinor topupWindowMinor } } } }")
             .dig("data", "viewer", "identity", "limits")
    expect(limits).to eq("maxBalanceMinor" => nil, "sendWindowMinor" => nil, "topupWindowMinor" => "5000000")
  end

  describe "submitBuyerProfile" do
    let(:mutation) do
      "mutation($input: SubmitBuyerProfileInput!) { " \
        "submitBuyerProfile(input: $input) { identity { tier } errors { code message } } }"
    end

    def submit(**overrides)
      input = { "firstName" => "Ada", "lastName" => "Lovelace", "country" => "GB", "idempotencyKey" => "p-1" }.merge(overrides)
      run_graphql(mutation, variables: { "input" => input }).dig("data", "submitBuyerProfile")
    end

    it "saves the profile as the signed-in buyer" do
      allow(identity_stub).to receive(:submit_buyer_profile).and_return(identity_proto)
      expect(submit).to eq("identity" => { "tier" => "BASIC" }, "errors" => [])
      expect(identity_stub).to have_received(:submit_buyer_profile).with(
        having_attributes(buyer_id: buyer, first_name: "Ada", country: "GB",
                          idempotency: having_attributes(actor: "buyer:#{buyer}", key: "p-1")),
        hash_including(:deadline)
      )
    end

    it "reports core's validation message" do
      invalid = GRPC::InvalidArgument.new("country must be a 2-letter ISO code")
      allow(identity_stub).to receive(:submit_buyer_profile).and_raise(invalid)
      expect(submit(country: "GBR")["errors"]).to eq([{ "code" => "INVALID",
                                                        "message" => "country must be a 2-letter ISO code" }])
    end

    it "needs a signed-in buyer" do
      input = { "firstName" => "A", "lastName" => "B", "country" => "US", "idempotencyKey" => "k" }
      result = run_graphql(mutation, variables: { "input" => input }, buyer_id: nil)
      expect(result.dig("errors", 0, "extensions", "code")).to eq("UNAUTHENTICATED")
    end
  end

  describe "verifyIdentityForTest" do
    let(:mutation) do
      "mutation { verifyIdentityForTest(input: { idempotencyKey: \"v-1\" }) { identity { tier } errors { code } } }"
    end

    it "verifies the buyer when the server allows it" do
      allow(identity_stub).to receive(:verify_buyer_for_test).and_return(identity_proto(tier: "VERIFIED", next_action: "none"))
      expect(run_graphql(mutation).dig("data",
                                       "verifyIdentityForTest")).to eq("identity" => { "tier" => "VERIFIED" }, "errors" => [])
    end

    it "says so when the server does not" do
      allow(identity_stub).to receive(:verify_buyer_for_test).and_raise(GRPC::PermissionDenied.new("disabled"))
      expect(run_graphql(mutation).dig("data", "verifyIdentityForTest", "errors")).to eq([{ "code" => "NOT_ALLOWED" }])
    end
  end

  describe "startIdentityVerification" do
    let(:mutation) do
      "mutation { startIdentityVerification(input: { idempotencyKey: \"s-1\" }) " \
        "{ url identity { tier } errors { code message } } }"
    end
    let(:check) { v1::VerificationRequest.new(check_id: "c-1", buyer_id: buyer, idempotency_key: "k", status: "PENDING") }

    it "starts the check in core, runs its workflow and returns Stripe's hosted page" do
      allow(identity_stub).to receive_messages(start_verification: check, get_buyer_identity: identity_proto)
      allow(identity_checks).to receive(:link).with("c-1").and_return("url" => "https://verify.stripe.com/start/x")

      payload = run_graphql(mutation).dig("data", "startIdentityVerification")

      expect(payload).to eq("url" => "https://verify.stripe.com/start/x", "identity" => { "tier" => "BASIC" }, "errors" => [])
      expect(identity_stub).to have_received(:start_verification).with(
        having_attributes(buyer_id: buyer, idempotency: having_attributes(actor: "buyer:#{buyer}", key: "s-1")),
        hash_including(:deadline)
      )
    end

    it "passes on core's refusal when the buyer has no profile yet" do
      allow(identity_stub).to receive(:start_verification)
        .and_raise(GRPC::FailedPrecondition.new("buyer must submit a profile before verifying"))
      errors = run_graphql(mutation).dig("data", "startIdentityVerification", "errors")
      expect(errors).to eq([{ "code" => "INVALID", "message" => "buyer must submit a profile before verifying" }])
    end

    it "asks for a retry when the workflow cannot be reached" do
      allow(identity_stub).to receive(:start_verification).and_return(check)
      allow(identity_checks).to receive(:link).and_raise(Temporalio::Error::RPCError.new("down", code: 14, raw_grpc_status: nil))
      expect(run_graphql(mutation).dig("data", "startIdentityVerification", "errors", 0, "code")).to eq("RETRY")
    end
  end
end
