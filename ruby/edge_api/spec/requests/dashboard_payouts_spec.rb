# frozen_string_literal: true

RSpec.describe "Paying out from the dashboard", type: :request do
  let(:payouts_stub) { instance_double(PB::PayoutsService::Stub) }
  let(:payout) do
    PB::Payout.new(id: "99999999-9999-4999-8999-999999999999", merchant_id:, amount: usd(9_850), status: :PAYOUT_STATUS_PENDING,
                   method: :PAYOUT_METHOD_INSTANT, requested_method: :PAYOUT_METHOD_INSTANT, requested: true, fee_minor: 150,
                   workflow_id: "payout-99999999", created_at: "2026-12-06T02:00:00Z")
  end
  let(:options) do
    PB::GetPayoutOptionsResponse.new(currency: "USD", available_minor: 10_000, payable_minor: 9_000, owed_minor: 1_000,
                                     minimum_minor: 100, instant_blocked: "bank_new", instant_maximum_minor: 9_000,
                                     instant_left_today: 10, fee_bps: 150, fee_minimum_minor: 50,
                                     bank: PB::PayoutBank.new(name: "First Bank", last4: "6789", kind: "bank_account",
                                                              instant: true),
                                     schedule: PB::PayoutSchedule.new(frequency: "weekly", weekday: 1,
                                                                      next_run: "2026-12-07T02:00:00Z"))
  end
  let(:wanted) { { amount: 10_000, fee: 150, method: "instant" } }
  let(:keyed) { session_headers("Idempotency-Key" => "press-1") }

  def usd(minor) = PB::Money.new(amount_minor: minor, currency: "USD")

  before do
    CoreClient.stub!(payouts: payouts_stub)
    allow(PayoutWorkflows).to receive(:start)
    allow(payouts_stub).to receive_messages(request_payout: PB::RequestPayoutResponse.new(payout:), get_payout_options: options)
  end

  it "shows anyone on the team what may go, what it costs and what is in the way" do
    sign_in_as(:viewer)
    get "/app/payouts/options", headers: session_headers

    expect(json).to include("available" => 10_000, "payable" => 9_000, "owed" => 1_000, "blocked" => nil,
                            "bank" => { "name" => "First Bank", "last4" => "6789", "kind" => "bank_account", "instant" => true })
    expect(json["instant"]).to include("blocked" => "bank_new", "fee_bps" => 150, "fee_minimum" => 50, "left_today" => 10)
    expect(json["schedule"]).to eq("frequency" => "weekly", "weekday" => 1, "day_of_month" => nil,
                                   "next_run" => "2026-12-07T02:00:00Z")
  end

  it "asks core for the payout with the fee the person saw, then sets it going" do
    sign_in_as(:owner, user_id: "44444444-4444-4444-8444-444444444444")
    post "/app/payouts", params: wanted, headers: keyed

    expect(response).to have_http_status(:created)
    expect(json).to include("status" => "pending", "method" => "instant", "amount" => 9_850, "fee" => 150)
    request = PB::RequestPayoutRequest.new(
      idempotency: PB::IdempotencyContext.new(actor: "merchant:#{merchant_id}", key: "press-1"), merchant_id:,
      amount: usd(10_000), method: :PAYOUT_METHOD_INSTANT, fee_minor: 150, requested_by: "44444444-4444-4444-8444-444444444444"
    )
    expect(payouts_stub).to have_received(:request_payout).with(request, anything)
    expect(PayoutWorkflows).to have_received(:start).with(payout)
    expect(accounts_stub).to have_received(:record_audit_event)
      .with(having_attributes(action: "payout.requested", target: payout.id), anything)
  end

  it "says why when core refuses" do
    sign_in_as(:owner)
    allow(payouts_stub).to receive(:request_payout)
      .and_raise(grpc_error(GRPC::FailedPrecondition, "a payout is already being sent", "in_progress"))
    post "/app/payouts", params: wanted, headers: keyed

    expect([response.status, json.dig("error", "code")]).to eq([409, "in_progress"])
    expect(PayoutWorkflows).not_to have_received(:start)
  end

  it "keeps the balance from a cashier" do
    sign_in_as(:cashier)
    get "/app/payouts/options", headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "refuses roles that may not move money, API keys and requests without a key" do
    %i[viewer support developer].each do |role|
      sign_in_as(role)
      post "/app/payouts", params: wanted, headers: keyed
      expect(response).to have_http_status(:forbidden)
      post "/app/payouts/schedule", params: { frequency: "manual" }, headers: session_headers
      expect(response).to have_http_status(:forbidden)
    end
    post "/app/payouts", params: wanted, headers: auth_headers("Idempotency-Key" => "press-1")
    expect(response).to have_http_status(:unauthorized)
    sign_in_as(:owner)
    post "/app/payouts", params: wanted, headers: session_headers
    expect(response).to have_http_status(:bad_request)
    expect(payouts_stub).not_to have_received(:request_payout)
  end

  it "refuses amounts and speeds it does not know" do
    sign_in_as(:owner)
    [{ amount: "lots" }, { amount: -1 }, { fee: nil }, { method: "teleport" }, { currency: "dollars" }].each do |wrong|
      post "/app/payouts", params: wanted.merge(wrong), headers: keyed
      expect(response).to have_http_status(:bad_request)
    end
  end

  it "changes the schedule" do
    sign_in_as(:owner)
    allow(payouts_stub).to receive(:set_payout_schedule)
      .and_return(PB::SetPayoutScheduleResponse.new(schedule: PB::PayoutSchedule.new(frequency: "monthly", day_of_month: 31)))
    post "/app/payouts/schedule", params: { frequency: "monthly", day_of_month: 31 }, headers: session_headers

    expect(json).to include("frequency" => "monthly", "day_of_month" => 31)
    expect(payouts_stub).to have_received(:set_payout_schedule)
      .with(having_attributes(merchant_id:, schedule: PB::PayoutSchedule.new(frequency: "monthly", day_of_month: 31)), anything)
  end

  describe PayoutWorkflows do
    let(:client) { instance_double(Temporalio::Client) }

    before do
      allow(described_class).to receive(:start).and_call_original
      allow(PaymentWorkflows).to receive(:client).and_return(client)
    end

    it "runs under the payout's own workflow id and leaves an outage to the recovery sweep" do
      allow(client).to receive(:start_workflow)
      expect(described_class.start(payout)).to be(true)
      expect(client).to have_received(:start_workflow)
        .with("PayoutWorkflow", { "payout_id" => payout.id }, hash_including(id: "payout-99999999", task_queue: "jwallet-core"))

      allow(client).to receive(:start_workflow)
        .and_raise(Temporalio::Error::RPCError.new("down", code: 14, raw_grpc_status: nil))
      expect(described_class.start(payout)).to be(false)
    end
  end
end
