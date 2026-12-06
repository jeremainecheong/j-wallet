# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities do
  let(:sessions) { instance_double(Stripe::Identity::VerificationSessionService) }
  let(:client) do
    identity = instance_double(Stripe::IdentityService, verification_sessions: sessions)
    instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, identity:))
  end
  let(:buyer_id) { "7d5c1a2e-3f4b-4c5d-8e9f-0a1b2c3d4e5f" }
  let(:check_id) { "0b6f3a8c-1d2e-4f50-9a1b-2c3d4e5f6a7b" }

  def session(**fields)
    Stripe::Identity::VerificationSession.construct_from(
      { id: "vs_1", object: "identity.verification_session", status: "requires_input", last_error: nil,
        url: "https://verify.stripe.com/start/x" }.merge(fields)
    )
  end

  describe Jwallet::StripeBridge::Activities::CreateVerificationSession do
    it "creates a document-and-selfie session with core's durable key and only ids as metadata" do
      allow(sessions).to receive(:create).and_return(session)
      input = { "check_id" => check_id, "buyer_id" => buyer_id, "idempotency_key" => "identity-check-#{check_id}",
                "workflow_id" => "buyer-verification-#{check_id}", "return_url" => "https://app/wallet/verify" }

      expect(described_class.new(client:).execute(input)).to eq("session_id" => "vs_1")
      expect(sessions).to have_received(:create).with(
        { type: "document", client_reference_id: buyer_id,
          options: { document: { require_matching_selfie: true, require_live_capture: true } },
          return_url: "https://app/wallet/verify",
          metadata: { jwallet_buyer_id: buyer_id, jwallet_check_id: check_id,
                      jwallet_workflow_id: "buyer-verification-#{check_id}" } },
        { idempotency_key: "identity-check-#{check_id}" }
      )
    end
  end

  describe Jwallet::StripeBridge::Activities::RetrieveVerificationSession do
    it "keeps the status and error code, never the verified outputs" do
      allow(sessions).to receive(:retrieve).and_return(
        session(status: "requires_input", last_error: { code: "document_expired", reason: "expired" },
                verified_outputs: { first_name: "Ada", dob: { year: 1815 } })
      )

      result = described_class.new(client:).execute("session_id" => "vs_1")
      expect(result.except("observed_at")).to eq(
        "snapshot" => { "id" => "vs_1", "status" => "requires_input", "last_error" => { "code" => "document_expired" } },
        "url" => "https://verify.stripe.com/start/x"
      )
      expect(Time.iso8601(result["observed_at"])).to be_within(5).of(Time.now)
      expect(sessions).to have_received(:retrieve).with("vs_1", {}, {})
    end

    it "reports a verified session with no error" do
      allow(sessions).to receive(:retrieve).and_return(session(status: "verified", url: nil))
      result = described_class.new(client:).execute("session_id" => "vs_1")
      expect(result["snapshot"]).to eq("id" => "vs_1", "status" => "verified", "last_error" => nil)
      expect(result["url"]).to be_nil
    end
  end
end
