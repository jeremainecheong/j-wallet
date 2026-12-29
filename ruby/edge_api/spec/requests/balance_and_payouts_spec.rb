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

  describe "GET /v1/payouts/:id" do
    let(:summary) do
      PB::PayoutSummary.new(payments_minor: 12_500, fees_minor: -300, refunds_minor: -700, payment_count: 2,
                            transaction_count: 3)
    end
    let(:explained) do
      PB::ExplainPayoutResponse.new(
        payout: payout.tap { it.paid_at = "2026-12-07T02:00:00Z" }, complete: true, components_total_minor: 11_500, summary:,
        components: [PB::PayoutComponent.new(kind: "funds_release", amount_minor: 11_500, reference_type: "funds.release",
                                             reference_id: "rel-1")]
      )
    end

    before { allow(payouts_stub).to receive(:explain_payout).and_return(explained) }

    it "shows what the payout is made of, in figures that add up and in components" do
      get "/v1/payouts/#{payout_id}", headers: auth_headers

      expect(json).to include("id" => payout_id, "reconciled" => true, "paid_at" => Time.utc(2026, 12, 7, 2).to_i,
                              "summary" => { "payments" => 12_500, "fees" => -300, "refunds" => -700, "disputes" => 0,
                                             "held" => 0, "carried_over" => 0, "kept" => 0, "other" => 0, "rewards" => 0,
                                             "prepaid" => 0,
                                             "payment_count" => 2, "transaction_count" => 3 },
                              "components" => [{ "kind" => "funds_release", "amount" => 11_500, "source_type" => "funds.release",
                                                 "source" => "rel-1" }])
    end

    it "does not call a payout reconciled when its figures are a cent out" do
      summary.fees_minor = -301
      get "/v1/payouts/#{payout_id}", headers: auth_headers
      expect(json["reconciled"]).to be(false)
    end
  end

  describe "GET /v1/payouts/:id/transactions" do
    let(:line) do
      PB::PayoutTransaction.new(id: "aaaaaaaa-9999-4999-8999-999999999999", type: "payment", amount_minor: 10_000, fee_minor: 290,
                                net_minor: 9_710, order_id: "bbbbbbbb-9999-4999-8999-999999999999", merchant_reference: "HM-1",
                                source_id: "pay-1", created_at: "2026-12-05T09:00:00Z")
    end

    it "lists the sales behind a payout, up to 1000 at a time" do
      allow(payouts_stub).to receive(:list_payout_transactions)
        .and_return(PB::ListPayoutTransactionsResponse.new(payout:, transactions: [line], has_more: true))

      get "/v1/payouts/#{payout_id}/transactions?limit=1000", headers: auth_headers

      expect(json).to eq(
        "object" => "list", "url" => "/v1/payouts/#{payout_id}/transactions", "has_more" => true,
        "data" => [{ "id" => line.id, "object" => "payout_transaction", "type" => "payment", "amount" => 10_000, "fee" => 290,
                     "net" => 9_710, "currency" => "usd", "order" => line.order_id, "merchant_reference" => "HM-1",
                     "source" => "pay-1", "created" => Time.utc(2026, 12, 5, 9).to_i }]
      )
      expect(payouts_stub).to have_received(:list_payout_transactions).with(having_attributes(payout_id:, limit: 1000), anything)
    end

    it "refuses a page over 1000 and a cursor from another list" do
      get "/v1/payouts/#{payout_id}/transactions?limit=1001", headers: auth_headers
      expect(json["error"]).to include("param" => "limit", "message" => "limit must be between 1 and 1000")

      allow(payouts_stub).to receive(:list_payout_transactions).and_raise(GRPC::InvalidArgument)
      get "/v1/payouts/#{payout_id}/transactions?starting_after=x", headers: auth_headers
      expect(json["error"]).to include("param" => "starting_after")
    end
  end

  it "hides another merchant's payout" do
    allow(payouts_stub).to receive(:explain_payout).and_return(PB::ExplainPayoutResponse.new(payout: payout(merchant: "other")))

    get "/v1/payouts/#{payout_id}", headers: auth_headers

    expect(response).to have_http_status(:not_found)
  end
end
