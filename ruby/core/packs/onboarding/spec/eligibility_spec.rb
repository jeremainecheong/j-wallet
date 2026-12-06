# frozen_string_literal: true

RSpec.describe Onboarding::Eligibility do
  let(:merchant) { { status: "ACTIVE" } }
  let(:requirements) { { "currently_due" => [], "past_due" => [], "disabled_reason" => nil } }
  let(:account) do
    { stripe_account_id: "acct_1", payouts_enabled: true,
      capabilities: JSON.generate("transfers" => "active"), requirements: JSON.generate(requirements) }
  end

  def decide(account: self.account, merchant: self.merchant, restrictions: [])
    described_class.decide(merchant:, account:, restrictions:)
  end

  it "allows both products for an active merchant with a verified account" do
    expect(decide).to eq("accept_payments" => { "eligible" => true, "reasons" => [] },
                         "receive_payouts" => { "eligible" => true, "reasons" => [] })
  end

  it "refuses both products without a connected account" do
    expect(decide(account: nil).values.flat_map { |d| d["reasons"] }.uniq).to eq(["no_connected_account"])
  end

  it "refuses payments until transfers are active, since money leaves only by transfer" do
    pending_account = account.merge(capabilities: JSON.generate("transfers" => "pending"))
    expect(decide(account: pending_account)["accept_payments"]["reasons"]).to eq(["capability_transfers_pending"])
  end

  it "refuses only payouts when Stripe has disabled them" do
    result = decide(account: account.merge(payouts_enabled: false))
    expect(result["accept_payments"]["eligible"]).to be(true)
    expect(result["receive_payouts"]["reasons"]).to eq(["payouts_disabled"])
  end

  it "refuses both while requirements are past due" do
    overdue = account.merge(requirements: JSON.generate(requirements.merge("past_due" => ["individual.id_number"],
                                                                           "disabled_reason" => "requirements.past_due")))
    expect(decide(account: overdue)["accept_payments"]["reasons"])
      .to eq(["stripe_disabled:requirements.past_due", "requirements_past_due"])
  end

  it "applies an ops restriction to its product only" do
    result = decide(restrictions: [{ product: "receive_payouts", reason: "fraud_review" }])
    expect(result["accept_payments"]["eligible"]).to be(true)
    expect(result["receive_payouts"]["reasons"]).to eq(["restricted:fraud_review"])
  end

  it "refuses a suspended merchant" do
    expect(decide(merchant: { status: "SUSPENDED" })["accept_payments"]["reasons"]).to eq(["merchant_suspended"])
  end
end

RSpec.describe Onboarding::Verification do
  let(:snapshot) do
    { "details_submitted" => true, "payouts_enabled" => true, "capabilities" => { "transfers" => "active" },
      "requirements" => { "currently_due" => [], "past_due" => [], "pending_verification" => [], "disabled_reason" => nil } }
  end

  def status_with(requirements: {}, **overrides)
    described_class.status(snapshot.merge(overrides).merge("requirements" => snapshot["requirements"].merge(requirements)), ["transfers"])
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
