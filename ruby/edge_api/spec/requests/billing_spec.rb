# frozen_string_literal: true

RSpec.describe "Dashboard billing", type: :request do
  let(:billing_stub) { instance_double(PB::BillingService::Stub) }
  let(:account_id) { "77777777-7777-4777-8777-777777777777" }
  let(:rates) { PB::Rates.new(card_fee_bps: 310, card_fee_fixed: 30, wallet_fee_bps: 100, wallet_fee_fixed: 0) }
  let(:starts_at) { Google::Protobuf::Timestamp.new(seconds: 1_798_761_600) }
  let(:growth) do
    PB::Plan.new(code: "growth", version: 1, name: "Growth", description: "Lower rates", monthly_price: usd(4_900), rates:,
                 included_payments: 5_000, overage_price: usd(2), limits: { "api_keys" => 15 })
  end
  let(:billing) do
    PB::Billing.new(
      account_id:, plan: growth, status: "active", current_period_start: starts_at, current_period_end: starts_at, rates:,
      card: PB::BillingCard.new(brand: "visa", last4: "4242", exp_month: 12, exp_year: 2034), has_customer: true,
      usage: PB::Usage.new(from: starts_at, to: starts_at, payments: 5_010, volume: usd(900_000), fees: usd(9_000),
                           included_payments: 5_000, overage_payments: 10, overage_amount: usd(20),
                           days: [PB::UsageDay.new(day: "2027-01-01", payments: 5_010, volume_minor: 900_000)]),
      limits: [PB::PlanLimit.new(name: "api_keys", used: 1, maximum: 15), PB::PlanLimit.new(name: "team_members", used: 0)]
    )
  end
  let(:base) { "/app/organisations/#{organisation_id}/billing" }
  let(:return_url) { "https://app.test/dashboard/billing" }

  def usd(amount_minor) = PB::Money.new(amount_minor:, currency: "USD")

  before do
    CoreClient.stub!(billing: billing_stub)
    allow(billing_stub).to receive(:get_billing).with(PB::GetBillingRequest.new(merchant_id:), any_args).and_return(billing)
    allow(billing_stub).to receive(:list_plans).and_return(PB::ListPlansResponse.new(plans: [growth]))
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[business.view billing.manage])
  end

  it "shows the plan, rates, usage, limits and card" do
    get base, headers: session_headers
    expect(json).to include("id" => account_id, "status" => "active", "pending_plan" => nil, "has_portal" => true,
                            "rates" => { "card" => { "bps" => 310, "fixed" => 30 }, "wallet" => { "bps" => 100, "fixed" => 0 } },
                            "card" => include("last4" => "4242"), "current_period_end" => "2027-01-01T00:00:00Z")
    expect(json["plan"]).to include("id" => "growth", "included_payments" => 5_000, "limits" => { "api_keys" => 15 })
    expect(json["usage"]).to include("overage_payments" => 10, "overage_amount" => { "amount_minor" => 20, "currency" => "USD" })
    expect(json["limits"].last).to eq("name" => "team_members", "used" => 0, "maximum" => nil)
  end

  it "says free for a merchant that never subscribed" do
    billing.status = ""
    billing.plan.clear_included_payments
    get base, headers: session_headers
    expect(json).to include("status" => "free", "plan" => include("included_payments" => nil))
  end

  it "lists the plans on sale and the invoices" do
    invoice = PB::BillingInvoice.new(id: "in_1", number: "JW-1", status: "open", amount_due: usd(4_900), amount_paid: usd(0),
                                     hosted_url: "https://stripe.test/in_1", issued_at: starts_at)
    allow(billing_stub).to receive(:list_billing_invoices).and_return(PB::ListBillingInvoicesResponse.new(invoices: [invoice]))
    get base, headers: session_headers
    expect(json["plans"].map { it["id"] }).to eq(["growth"])
    get "#{base}/invoices", headers: session_headers
    expect(json["data"]).to contain_exactly(include("id" => "in_1", "status" => "open", "paid_at" => nil, "pdf_url" => nil))
  end

  it "sends the merchant to a page to pay on, or shows the new plan" do
    allow(BillingWorkflows).to receive(:change_plan)
      .and_return({ "status" => "redirect", "url" => "https://stripe.test/cs_1" }, { "status" => "changed" })
    post "#{base}/plan", params: { plan: "growth", return_url: }, headers: session_headers
    expect(json).to eq("url" => "https://stripe.test/cs_1")
    expect(BillingWorkflows).to have_received(:change_plan).with(account_id:, plan: "growth", return_url:)
    post "#{base}/plan", params: { plan: "growth", return_url: }, headers: session_headers
    expect(json["id"]).to eq(account_id)
  end

  it "passes on why a change was refused" do
    { BillingWorkflows::Refused.new("StripeCardError", "Your card was declined.") => [402, "card_declined"],
      BillingWorkflows::Refused.new("CoreInvalidArgument", "no such plan") => [400, "parameter_invalid"],
      BillingWorkflows::Refused.new("StripeAuthentication", "bad key sk_test_1") => [502, "billing_unavailable"],
      BillingWorkflows::Busy.new("busy") => [409, "billing_change_in_progress"],
      BillingWorkflows::StillWorking.new("slow") => [503, "service_unavailable"] }.each do |error, (status, code)|
      allow(BillingWorkflows).to receive(:change_plan).and_raise(error)
      post "#{base}/plan", params: { plan: "scale", return_url: }, headers: session_headers
      expect([response.status, json.dig("error", "code")]).to eq([status, code])
      expect(response.body).not_to include("sk_test_1")
    end
  end

  it "needs a plan and a web address to come back to" do
    post "#{base}/plan", params: { return_url: }, headers: session_headers
    expect(json.dig("error", "param")).to eq("plan")
    post "#{base}/plan", params: { plan: "growth", return_url: "javascript:alert(1)" }, headers: session_headers
    expect(json.dig("error", "param")).to eq("return_url")
  end

  it "opens the portal for a customer, and syncs" do
    allow(BillingWorkflows).to receive(:portal).and_return("https://stripe.test/portal", nil)
    allow(BillingWorkflows).to receive(:sync)
    post "#{base}/portal", params: { return_url: }, headers: session_headers
    expect(json["url"]).to eq("https://stripe.test/portal")
    post "#{base}/portal", params: { return_url: }, headers: session_headers
    expect(response).to have_http_status(:conflict)
    post "#{base}/sync", headers: session_headers
    expect(json["id"]).to eq(account_id)
    expect(BillingWorkflows).to have_received(:sync).with(account_id)
  end

  it "shows the live merchant's rates when asked, and nobody else's" do
    live = PB::GetBillingRequest.new(merchant_id: live_merchant_id)
    allow(billing_stub).to receive(:get_billing).with(live, any_args).and_return(billing)
    get base, params: { merchant_id: live_merchant_id }, headers: session_headers
    expect(response).to have_http_status(:ok)
    get base, params: { merchant_id: SecureRandom.uuid }, headers: session_headers
    expect(response).to have_http_status(:not_found)
    get "/app/organisations/#{SecureRandom.uuid}/billing", headers: session_headers
    expect(response).to have_http_status(:not_found)
  end

  it "lets everyone on the team look, and only owners and admins change" do
    member_of_organisation(:viewer)
    get base, headers: session_headers
    expect(response).to have_http_status(:ok)
    post "#{base}/plan", params: { plan: "growth", return_url: }, headers: session_headers
    expect(response).to have_http_status(:forbidden)

    member_of_organisation(:owner, permissions: %w[business.view billing.manage])
    allow(BillingWorkflows).to receive(:change_plan).and_return({ "status" => "changed" })
    post "#{base}/plan", params: { plan: "growth", return_url: }, headers: session_headers
    expect(response).to have_http_status(:ok)
    expect(accounts_stub).to have_received(:record_audit_event)
      .with(have_attributes(action: "billing.plan_requested"), any_args)
  end
end
