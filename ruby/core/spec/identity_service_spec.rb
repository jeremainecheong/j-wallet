# frozen_string_literal: true

require "jwallet/core/identity_service"
require "jwallet/core/wallet_service"

RSpec.describe Jwallet::Core::IdentityService, :db do
  def v1 = described_class::V1

  subject(:service) { described_class.new(db:, allow_test_verification: true) }

  let(:buyer) { SecureRandom.uuid }

  def idem = v1::IdempotencyContext.new(actor: "buyer:#{buyer}", key: SecureRandom.uuid)

  def submit
    service.submit_buyer_profile(v1::SubmitBuyerProfileRequest.new(idempotency: idem, buyer_id: buyer, first_name: "Ada",
                                                                   last_name: "Lovelace", country: "gb"), nil)
  end

  it "walks a buyer from UNVERIFIED to VERIFIED through a Stripe Identity session" do
    identity = service.get_buyer_identity(v1::GetBuyerIdentityRequest.new(buyer_id: buyer), nil)
    expect(identity.tier).to eq("UNVERIFIED")
    expect(identity.limits.max_balance_minor).to eq(250_00)
    expect(identity.profile).to be_nil

    expect(submit.profile.country).to eq("GB")
    check = service.start_verification(v1::StartVerificationRequest.new(idempotency: idem, buyer_id: buyer), nil)
    expect(check.session_id).to eq("")
    recorded = service.record_verification_session(
      v1::RecordVerificationSessionRequest.new(check_id: check.check_id, session_id: "vs_spec_#{buyer[0, 8]}"), nil
    )
    expect(recorded.session_id).to start_with("vs_spec_")
    expect(service.get_verification_request(v1::GetVerificationRequestRequest.new(check_id: check.check_id), nil))
      .to eq(recorded)

    snapshot = JSON.generate("id" => recorded.session_id, "status" => "verified", "last_error" => nil)
    identity = service.apply_verification_snapshot(
      v1::ApplyVerificationSnapshotRequest.new(snapshot_json: snapshot, observed_at: Time.now.utc.iso8601(6)), nil
    )
    expect(identity.tier).to eq("VERIFIED")
    expect(identity.limits.has_max_balance_minor?).to be(false)
    expect(identity.verification.status).to eq("VERIFIED")
    found = service.find_buyer_by_session(v1::FindBuyerBySessionRequest.new(session_id: recorded.session_id), nil)
    expect(found.buyer_id).to eq(buyer)
  end

  it "maps identity errors to gRPC status codes" do
    start = v1::StartVerificationRequest.new(idempotency: idem, buyer_id: buyer)
    expect { service.start_verification(start, nil) }.to raise_error(GRPC::FailedPrecondition, /profile/)
    bad = v1::SubmitBuyerProfileRequest.new(idempotency: idem, buyer_id: buyer, first_name: "", last_name: "L", country: "US")
    expect { service.submit_buyer_profile(bad, nil) }.to raise_error(GRPC::InvalidArgument)
    lift = v1::LiftBuyerRestrictionRequest.new(idempotency: idem, restriction_id: SecureRandom.uuid)
    expect { service.lift_buyer_restriction(lift, nil) }.to raise_error(GRPC::NotFound)
  end

  it "places and lifts restrictions" do
    restriction = service.restrict_buyer(
      v1::RestrictBuyerRequest.new(idempotency: idem, buyer_id: buyer, product: "top_up", reason: "chargebacks"), nil
    )
    expect(restriction).to have_attributes(product: "top_up", lifted: false)
    lifted = service.lift_buyer_restriction(
      v1::LiftBuyerRestrictionRequest.new(idempotency: idem, restriction_id: restriction.restriction_id), nil
    )
    expect(lifted.lifted).to be(true)
  end

  it "refuses test verification unless the server enables it" do
    locked = described_class.new(db:, allow_test_verification: false)
    request = v1::VerifyBuyerForTestRequest.new(idempotency: idem, buyer_id: buyer)
    expect { locked.verify_buyer_for_test(request, nil) }.to raise_error(GRPC::PermissionDenied)
    expect(service.verify_buyer_for_test(request, nil).tier).to eq("VERIFIED")
  end

  it "reports limit refusals with a machine-readable error code" do
    wallets = Jwallet::Core::WalletService.new(db:, allow_test_funding: true)
    from = Wallet.open(db, owner_id: buyer, currency: "USD")
    to = new_wallet
    request = v1::TransferRequest.new(idempotency: idem, from_wallet_id: from, to_wallet_id: to,
                                      amount: v1::Money.new(amount_minor: 1, currency: "USD"))
    expect { wallets.transfer(request, nil) }.to raise_error(GRPC::FailedPrecondition) { |e|
      expect(e.metadata).to include("error-code" => "verification_required")
    }
  end
end
