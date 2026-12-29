# frozen_string_literal: true

RSpec.describe Onboarding::Eligibility do
  let(:merchant) { { status: "ACTIVE", mode: "LIVE" } }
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

  it "lets a test business take payments before it is verified, but not be paid out" do
    result = decide(account: nil, merchant: { status: "ACTIVE", mode: "TEST" })
    expect(result["accept_payments"]).to eq("eligible" => true, "reasons" => [])
    expect(result["receive_payouts"]["reasons"]).to eq(["no_connected_account"])
  end

  it "stops a restricted or suspended test business from taking payments" do
    result = decide(account: nil, merchant: { status: "SUSPENDED", mode: "TEST" },
                    restrictions: [{ product: "accept_payments", reason: "fraud_review" }])
    expect(result["accept_payments"]["reasons"]).to eq(["merchant_suspended", "restricted:fraud_review"])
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
