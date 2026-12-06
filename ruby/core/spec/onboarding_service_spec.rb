# frozen_string_literal: true

require "jwallet/core/onboarding_service"

RSpec.describe Jwallet::Core::OnboardingService, :db do
  def v1 = Jwallet::Core::V1
  def idem = v1::IdempotencyContext.new(actor: "spec", key: SecureRandom.uuid)

  subject(:service) { described_class.new(db:) }

  let(:merchant_id) { new_merchant(verified: false) }
  let(:account_id) { "acct_#{SecureRandom.hex(8)}" }

  def submit(**overrides)
    representative = v1::Person.new(first_name: "Rae", last_name: "Lin", email: "rae@maple.example")
    request = v1::SubmitApplicationRequest.new(
      idempotency: idem, merchant_id:, business_type: "individual", legal_name: "Rae Lin", country: "US",
      support_email: "rae@maple.example", capabilities: ["transfers"], representative:, **overrides
    )
    service.submit_application(request, nil)
  end

  it "takes an application, records the Stripe account and reports what Stripe verified" do
    expect(submit.status).to eq("ACCOUNT_PENDING")
    request = service.get_connected_account_request(v1::GetConnectedAccountRequestRequest.new(merchant_id:), nil)
    expect(request.stripe_account_id).to eq("")
    expect(request.requested_capabilities).to eq(["transfers"])

    service.record_connected_account(v1::RecordConnectedAccountRequest.new(merchant_id:, stripe_account_id: account_id), nil)
    snapshot = { id: account_id, charges_enabled: false, payouts_enabled: false, details_submitted: true,
                 capabilities: { transfers: "pending" },
                 requirements: { currently_due: [], past_due: [], pending_verification: ["individual.id_number"],
                                 disabled_reason: "requirements.pending_verification", current_deadline: 1_900_000_000 } }
    onboarding = service.apply_account_snapshot(
      v1::ApplyAccountSnapshotRequest.new(snapshot_json: JSON.generate(snapshot), observed_at: Time.now.utc.iso8601(6)), nil
    ).onboarding

    expect(onboarding.verification_status).to eq("VERIFICATION_PENDING")
    expect(onboarding.capabilities.to_h).to eq("transfers" => "pending")
    expect(onboarding.current_deadline).to eq(1_900_000_000)
    expect(onboarding.eligibility.map do |e|
      [e.product, e.eligible]
    end).to eq([["accept_payments", false], ["receive_payouts", false]])
    expect(service.find_merchant_by_account(v1::FindMerchantByAccountRequest.new(stripe_account_id: account_id), nil).merchant_id)
      .to eq(merchant_id)
  end

  it "maps errors to status codes" do
    expect { submit(representative: nil) }.to raise_error(GRPC::InvalidArgument, /representative/)
    submit
    expect { submit }.to raise_error(GRPC::FailedPrecondition, /already applied/)
    expect do
      service.get_connected_account_request(v1::GetConnectedAccountRequestRequest.new(merchant_id: new_merchant(verified: false)),
                                            nil)
    end
      .to raise_error(GRPC::NotFound)
    expect { service.apply_account_snapshot(v1::ApplyAccountSnapshotRequest.new(snapshot_json: "{", observed_at: "x"), nil) }
      .to raise_error(GRPC::InvalidArgument)
  end

  it "restricts and lifts a product" do
    request = v1::RestrictProductRequest.new(idempotency: idem, merchant_id:, product: "accept_payments", reason: "kyb_review")
    restriction = service.restrict_product(request, nil).restriction
    lifted = service.lift_restriction(
      v1::LiftRestrictionRequest.new(idempotency: idem, restriction_id: restriction.restriction_id), nil
    )
    expect(lifted.restriction.lifted).to be(true)
    onboarding = service.get_onboarding(v1::GetOnboardingRequest.new(merchant_id:), nil).onboarding
    expect(onboarding.verification_status).to eq("NOT_SUBMITTED")
    expect(onboarding.restrictions).to be_empty
  end
end
