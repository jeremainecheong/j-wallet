# frozen_string_literal: true

RSpec.describe "Subscriptions API", type: :request do
  let(:service) { instance_double(PB::SubscriptionsService::Stub) }
  let(:plan_id) { "9c1d2e3f-4a5b-4c6d-8e7f-0a1b2c3d4e5f" }
  let(:sub_id) { "3b7f0a52-9d1c-4e6a-8f24-5c0d1e2f3a4b" }
  let(:start) { 1_798_531_200 }

  def usd(minor) = PB::Money.new(amount_minor: minor, currency: "USD")
  def at(seconds) = Google::Protobuf::Timestamp.new(seconds:)

  def plan(**)
    PB::SubscriptionPlan.new(id: plan_id, code: "k7m2xq9rtb", merchant_id:, name: "Coffee pass", price: usd(2_500),
                             period_unit: "MONTH", period_count: 1, trial_days: 7, status: "ACTIVE", active: 41, trialing: 6,
                             created_at: at(start), **)
  end

  def subscription(**)
    PB::Subscription.new(id: sub_id, plan:, buyer_id: "1e2d3c4b-5a69-4788-9a0b-c1d2e3f4a5b6", buyer_email: "ana@example.com",
                         status: "ACTIVE", pay_with: "WALLET", period_start: at(start), period_end: at(start + 100),
                         created_at: at(start), **)
  end

  before { CoreClient.stub!(subscriptions: service) }

  describe "plans" do
    it "creates one and returns the address where people join" do
      allow(service).to receive(:create_subscription_plan).and_return(PB::CreateSubscriptionPlanResponse.new(plan:))
      post "/v1/subscription_plans", params: { name: "Coffee pass", amount: 2_500, currency: "usd", trial_days: 7 },
                                     headers: auth_headers("Idempotency-Key" => "pass")

      expect(json).to include("object" => "subscription_plan", "amount" => 2_500,
                              "url" => "http://localhost:3000/join/k7m2xq9rtb",
                              "period_unit" => "month", "status" => "active",
                              "subscribers" => { "active" => 41, "trialing" => 6, "past_due" => 0, "paused" => 0 })
      expect(service).to have_received(:create_subscription_plan) do |request, **|
        expect(request.idempotency.to_h).to eq(actor: "merchant:#{merchant_id}", key: "pass")
        expect(request).to have_attributes(merchant_id:, period_unit: "MONTH", period_count: 1, trial_days: 7, price: usd(2_500))
      end
    end

    it "names the parameter that is wrong" do
      { period_unit: "day", trial_days: 9_999_999_999, period_count: "x" }.each do |name, value|
        post "/v1/subscription_plans", params: { name: "Pass", amount: 100, currency: "usd", name => value },
                                       headers: auth_headers
        expect(response).to have_http_status(:bad_request)
        expect(json["error"]).to include("param" => name.to_s)
      end
    end

    it "lists them, and shows one" do
      allow(service).to receive_messages(
        list_subscription_plans: PB::ListSubscriptionPlansResponse.new(plans: [plan], has_more: true),
        get_subscription_plan: PB::GetSubscriptionPlanResponse.new(plan:)
      )
      get "/v1/subscription_plans?limit=1", headers: auth_headers
      expect(json).to include("url" => "/v1/subscription_plans", "has_more" => true, "data" => [include("id" => plan_id)])
      get "/v1/subscription_plans/#{plan_id}", headers: auth_headers
      expect(json).to include("id" => plan_id)
    end

    it "changes only what is sent" do
      allow(service).to receive(:update_subscription_plan)
        .and_return(PB::UpdateSubscriptionPlanResponse.new(plan: plan(status: "CLOSED")))
      post "/v1/subscription_plans/#{plan_id}", params: { status: "closed" }, headers: auth_headers
      expect(json).to include("status" => "closed")
      expect(service).to have_received(:update_subscription_plan)
        .with(having_attributes(merchant_id:, id: plan_id, status: "CLOSED", has_name?: false, has_description?: false), anything)
    end
  end

  describe "subscriptions" do
    before do
      allow(service).to receive_messages(
        list_subscriptions: PB::ListSubscriptionsResponse.new(subscriptions: [subscription]),
        get_subscription: PB::GetSubscriptionResponse.new(subscription:, charges: [charge]),
        change_subscription: PB::ChangeSubscriptionResponse.new(subscription: subscription(ends: true, stopped_by: "SHOP"))
      )
    end

    let(:charge) do
      PB::SubscriptionCharge.new(id: "6d5c4b3a-2918-4706-95f4-e3d2c1b0a998", order_id: "5f1d3a52-6c0b-4c57-9a43-0b7f3c1e2d10",
                                 amount: usd(2_500), status: "PAID", tries: 1, period_start: at(start),
                                 period_end: at(start + 100), paid_at: at(start))
    end

    it "lists subscribers by state and plan" do
      get "/v1/subscriptions?status=past_due&plan=#{plan_id}", headers: auth_headers
      expect(json["data"]).to match([include("id" => sub_id, "plan_name" => "Coffee pass", "customer_email" => "ana@example.com",
                                             "pay_with" => "balance", "status" => "active", "stopped_by" => nil)])
      expect(service).to have_received(:list_subscriptions)
        .with(having_attributes(merchant_id:, status: "PAST_DUE", plan_id:), anything)

      get "/v1/subscriptions?status=happy", headers: auth_headers
      expect(json["error"]).to include("param" => "status")
    end

    it "shows one, and what it was charged for" do
      get "/v1/subscriptions/#{sub_id}", headers: auth_headers
      expect(json).to include("current_period_end" => start + 100)
      get "/v1/subscriptions/#{sub_id}/payments", headers: auth_headers
      expect(json["data"]).to match([include("order" => charge.order_id, "status" => "paid", "paid_at" => start)])
    end

    { "cancel" => [{}, :SUBSCRIPTION_CHANGE_CANCEL, 0],
      "cancel at once" => [{ immediately: true }, :SUBSCRIPTION_CHANGE_CANCEL_NOW, 0],
      "pause" => [{ months: 2 }, :SUBSCRIPTION_CHANGE_PAUSE, 2], "resume" => [{}, :SUBSCRIPTION_CHANGE_KEEP, 0] }
      .each do |name, (params, change, months)|
        it "can #{name}" do
          post "/v1/subscriptions/#{sub_id}/#{name.split.first}", params:, headers: auth_headers
          expect(response).to have_http_status(:ok)
          expect(json).to include("cancel_at_period_end" => true, "stopped_by" => "shop")
          expect(service).to have_received(:change_subscription)
            .with(having_attributes(merchant_id:, buyer_id: "", id: sub_id, change:, months:), anything)
        end
      end

    it "refuses what makes no sense" do
      post "/v1/subscriptions/#{sub_id}/pause", params: { months: 12 }, headers: auth_headers
      expect(json["error"]).to include("param" => "months")
      post "/v1/subscriptions/#{sub_id}/cancel", params: { immediately: "maybe" }, headers: auth_headers
      expect(json["error"]).to include("param" => "immediately")
      allow(service).to receive(:change_subscription)
        .and_raise(grpc_error(GRPC::FailedPrecondition, "not now", "subscription_not_now"))
      post "/v1/subscriptions/#{sub_id}/resume", headers: auth_headers
      expect(response).to have_http_status(:conflict)
      expect(json["error"]).to include("code" => "subscription_not_now")
    end

    it "hides who it is from team members who may not see customers" do
      sign_in_as(:viewer)
      get "/v1/subscriptions", headers: session_headers
      expect(json["data"].first).to include("customer_email" => nil)
      post "/v1/subscriptions/#{sub_id}/cancel", headers: session_headers
      expect(response).to have_http_status(:forbidden)
    end

    it "keeps cashiers out" do
      sign_in_as(:cashier)
      get "/v1/subscriptions", headers: session_headers
      expect(response).to have_http_status(:forbidden)
    end
  end

  it "says how they are doing, to those who may see the business" do
    results = PB::GetSubscriptionResultsResponse.new(
      monthly: usd(102_500), active: 41, trialing: 6, past_due: 2, paused: 3, joined: 9, left: 1, taken: usd(100_000),
      recovered: usd(5_000), weeks: [PB::SubscriptionWeek.new(starts_on: "2026-12-28", taken_minor: 25_000, payments: 10)]
    )
    allow(service).to receive(:get_subscription_results).with(having_attributes(merchant_id:), anything).and_return(results)
    sign_in_as(:owner)
    member_of_organisation(:owner)
    get "/app/organisations/#{organisation_id}/subscriptions", headers: session_headers
    expect(json).to include("monthly" => { "amount_minor" => 102_500, "currency" => "USD" },
                            "people" => { "active" => 41, "trialing" => 6, "past_due" => 2, "paused" => 3 },
                            "weeks" => [{ "starts_on" => "2026-12-28", "taken_minor" => 25_000, "payments" => 10 }])

    member_of_organisation(:cashier, permissions: %w[till.sell])
    get "/app/organisations/#{organisation_id}/subscriptions", headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end
end
