# frozen_string_literal: true

RSpec.describe "Balance and payouts API", type: :request do
  let(:funds_stub) { instance_double(PB::FundsService::Stub) }
  let(:payouts_stub) { instance_double(PB::PayoutsService::Stub) }
  let(:payout_id) { "99999999-9999-4999-8999-999999999999" }

  def usd(minor) = PB::Money.new(amount_minor: minor, currency: "USD")

  def payout(merchant: merchant_id)
    PB::Payout.new(id: payout_id, merchant_id: merchant, stripe_account_id: "acct_1", amount: usd(11_500),
                   status: :PAYOUT_STATUS_TRANSFERRED, component_count: 3, created_at: "2026-12-06T02:00:00Z")
  end

  before { CoreClient.stub!(funds: funds_stub, payouts: payouts_stub) }

  it "returns the merchant's balance by bucket" do
    allow(funds_stub).to receive(:get_merchant_balances).and_return(
      PB::GetMerchantBalancesResponse.new(pending: usd(0), available: usd(11_500), held: usd(1_000), reserved: usd(0),
                                          total: usd(12_500))
    )

    get "/v1/balance", headers: auth_headers

    expect(json).to eq("object" => "balance", "currency" => "usd", "pending" => 0, "available" => 11_500, "held" => 1_000,
                       "reserved" => 0, "total" => 12_500)
    expect(funds_stub).to have_received(:get_merchant_balances)
      .with(having_attributes(merchant_id:, currency: "USD"), hash_including(:deadline))
  end

  it "rejects a malformed currency" do
    get "/v1/balance?currency=dollars", headers: auth_headers
    expect(response).to have_http_status(:bad_request)
  end

  it "lists payouts newest first" do
    allow(payouts_stub).to receive(:list_payouts).and_return(PB::ListPayoutsResponse.new(payouts: [payout], has_more: false))

    get "/v1/payouts", headers: auth_headers

    expect(json["data"]).to eq([{ "id" => payout_id, "object" => "payout", "amount" => 11_500, "currency" => "usd",
                                  "status" => "in_transit", "component_count" => 3, "destination" => "acct_1",
                                  "failure_code" => nil, "created" => Time.utc(2026, 12, 6, 2).to_i,
                                  "method" => "standard", "requested_method" => "standard", "automatic" => true, "fee" => 0,
                                  "waived_fee" => 0, "bank_name" => nil, "bank_last4" => nil, "sent_at" => nil,
                                  "arrival_date" => nil, "paid_at" => nil,
                                  "failed_at" => nil, "released_at" => nil }])
    expect(payouts_stub).to have_received(:list_payouts).with(having_attributes(merchant_id:), anything)
  end

  it "says how an instant payout went and what it cost" do
    fast = payout
    fast["method"] = :PAYOUT_METHOD_STANDARD
    fast.requested_method = :PAYOUT_METHOD_INSTANT
    fast.requested = true
    fast.waived_fee_minor = 173
    fast.bank_name = "First Bank"
    fast.bank_last4 = "6789"
    fast.paid_at = "2026-12-08T02:00:00Z"
    allow(payouts_stub).to receive(:list_payouts).and_return(PB::ListPayoutsResponse.new(payouts: [fast]))

    get "/v1/payouts", headers: auth_headers

    expect(json["data"].first).to include(
      "method" => "standard", "requested_method" => "instant", "automatic" => false, "fee" => 0, "waived_fee" => 173,
      "bank_name" => "First Bank", "bank_last4" => "6789", "paid_at" => Time.utc(2026, 12, 8, 2).to_i
    )
  end

  it "shows a payout with the components that explain it" do
    explained = PB::ExplainPayoutResponse.new(
      payout:, complete: true, components_total_minor: 11_500,
      components: [PB::PayoutComponent.new(kind: "card_capture", amount_minor: 9_700, reference_type: "payments.payment",
                                           reference_id: "pay-1")]
    )
    allow(payouts_stub).to receive(:explain_payout).and_return(explained)

    get "/v1/payouts/#{payout_id}", headers: auth_headers

    expect(json).to include("id" => payout_id, "reconciled" => true,
                            "components" => [{ "kind" => "card_capture", "amount" => 9_700, "source_type" => "payments.payment",
                                               "source" => "pay-1" }])
  end

  it "hides another merchant's payout" do
    allow(payouts_stub).to receive(:explain_payout).and_return(PB::ExplainPayoutResponse.new(payout: payout(merchant: "other")))

    get "/v1/payouts/#{payout_id}", headers: auth_headers

    expect(response).to have_http_status(:not_found)
  end
end
