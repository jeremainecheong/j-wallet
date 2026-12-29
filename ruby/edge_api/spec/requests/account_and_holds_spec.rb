# frozen_string_literal: true

RSpec.describe "Account and holds API", type: :request do
  let(:onboarding_stub) { instance_double(PB::OnboardingService::Stub) }
  let(:funds_stub) { instance_double(PB::FundsService::Stub) }
  let(:link) { { "url" => "https://connect.stripe.test/setup/acct_1", "expires_at" => 1_796_600_000 } }

  def onboarding(submitted:, status:, accept: false, payouts: false, next_actions: [])
    PB::GetOnboardingResponse.new(onboarding: PB::Onboarding.new(
      merchant_id:, submitted:, verification_status: status, next_actions:,
      eligibility: [
        PB::ProductEligibility.new(product: "accept_payments", eligible: accept,
                                   reasons: accept ? [] : ["verification_pending"]),
        PB::ProductEligibility.new(product: "receive_payouts", eligible: payouts,
                                   reasons: payouts ? [] : ["verification_pending"])
      ]
    ))
  end

  before do
    CoreClient.stub!(onboarding: onboarding_stub, funds: funds_stub)
    allow(MerchantOnboarding).to receive(:link).and_return(link)
  end

  it "shows whether the merchant can take payments and what is still due" do
    allow(onboarding_stub).to receive(:get_onboarding)
      .and_return(onboarding(submitted: true, status: "ACTION_REQUIRED", next_actions: ["external_account"]))

    get "/v1/account", headers: auth_headers

    expect(json).to eq(
      "id" => merchant_id, "object" => "account", "livemode" => false,
      "onboarding_status" => "action_required",
      "charges_enabled" => false, "payouts_enabled" => false,
      "requirements" => { "currently_due" => ["external_account"], "current_deadline" => nil,
                          "disabled_reasons" => ["verification_pending"] },
      "restrictions" => []
    )
  end

  it "submits the application with the first onboarding link" do
    allow(onboarding_stub).to receive(:get_onboarding).and_return(onboarding(submitted: false, status: "NOT_SUBMITTED"))

    post "/v1/account/onboarding_link", params: { legal_name: "Shop LLC", support_email: "ops@shop.example",
                                                  return_url: "https://shop.example/done" }, headers: auth_headers

    expect(response).to have_http_status(:created)
    expect(json).to eq("object" => "account_link", "url" => link["url"], "expires_at" => link["expires_at"])
    expect(MerchantOnboarding).to have_received(:link).with(
      merchant_id, submit: true, legal_name: "Shop LLC", email: "ops@shop.example",
                   return_url: "https://shop.example/done", refresh_url: "https://shop.example/done"
    )
  end

  it "needs legal_name and support_email before the application exists" do
    allow(onboarding_stub).to receive(:get_onboarding).and_return(onboarding(submitted: false, status: "NOT_SUBMITTED"))

    post "/v1/account/onboarding_link", params: { legal_name: "Shop LLC" }, headers: auth_headers

    expect(response).to have_http_status(:bad_request)
    expect(json.dig("error", "param")).to eq("support_email")
    expect(MerchantOnboarding).not_to have_received(:link)
  end

  it "hands an already-applied merchant a fresh link without resubmitting" do
    allow(onboarding_stub).to receive(:get_onboarding).and_return(onboarding(submitted: true, status: "ACTION_REQUIRED"))

    post "/v1/account/onboarding_link", headers: auth_headers

    expect(response).to have_http_status(:created)
    expect(MerchantOnboarding).to have_received(:link).with(merchant_id, hash_including(submit: false))
  end

  it "rejects a return_url that is not a web URL" do
    allow(onboarding_stub).to receive(:get_onboarding).and_return(onboarding(submitted: true, status: "VERIFIED"))

    post "/v1/account/onboarding_link", params: { return_url: "javascript:alert(1)" }, headers: auth_headers

    expect(response).to have_http_status(:bad_request)
  end

  it "lists active holds and reserves" do
    hold_id = "66666666-6666-4666-8666-666666666666"
    hold = PB::Hold.new(id: hold_id, merchant_id:, kind: :HOLD_KIND_RESERVE,
                        amount: PB::Money.new(amount_minor: 290, currency: "USD"), reason: "rolling reserve",
                        status: :HOLD_STATUS_ACTIVE, reference_type: "funds.release", reference_id: "r1",
                        release_after: "2026-12-13T00:00:00Z")
    allow(funds_stub).to receive(:list_holds).and_return(PB::ListHoldsResponse.new(holds: [hold]))

    get "/v1/holds?status=active&currency=usd", headers: auth_headers

    expect(json["data"]).to eq([{ "id" => hold_id, "object" => "hold", "kind" => "reserve", "amount" => 290,
                                  "currency" => "usd", "reason" => "rolling reserve", "status" => "active",
                                  "source_type" => "funds.release", "source" => "r1",
                                  "release_after" => Time.utc(2026, 12, 13).to_i }])
    expect(funds_stub).to have_received(:list_holds)
      .with(having_attributes(merchant_id:, currency: "USD", status: :HOLD_STATUS_ACTIVE), anything)
  end

  it "rejects an unknown hold status" do
    get "/v1/holds?status=frozen", headers: auth_headers
    expect(response).to have_http_status(:bad_request)
  end
end
