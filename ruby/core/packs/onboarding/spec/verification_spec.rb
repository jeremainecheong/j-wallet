# frozen_string_literal: true

RSpec.describe Onboarding::Verification do
  let(:snapshot) do
    { "details_submitted" => true, "payouts_enabled" => true, "capabilities" => { "transfers" => "active" },
      "requirements" => { "currently_due" => [], "past_due" => [], "pending_verification" => [], "disabled_reason" => nil } }
  end

  def status_with(requirements: {}, **overrides)
    described_class.status(snapshot.merge(overrides).merge("requirements" => snapshot["requirements"].merge(requirements)),
                           ["transfers"])
  end

  it "names each stage" do
    expect(status_with).to eq("VERIFIED")
    expect(status_with("details_submitted" => false)).to eq("ACTION_REQUIRED")
    expect(status_with(requirements: { "currently_due" => ["external_account"] })).to eq("ACTION_REQUIRED")
    expect(status_with(requirements: { "disabled_reason" => "requirements.pending_verification" })).to eq("VERIFICATION_PENDING")
    expect(status_with("capabilities" => { "transfers" => "pending" })).to eq("VERIFICATION_PENDING")
    expect(status_with(requirements: { "past_due" => ["individual.dob.day"] })).to eq("RESTRICTED")
    expect(status_with(requirements: { "disabled_reason" => "rejected.fraud" })).to eq("REJECTED")
  end
end
