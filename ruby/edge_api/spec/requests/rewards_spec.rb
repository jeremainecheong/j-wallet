# frozen_string_literal: true

RSpec.describe "Dashboard rewards", type: :request do
  let(:rewards_stub) { instance_double(PB::RewardsService::Stub) }
  let(:billing_stub) { instance_double(PB::BillingService::Stub) }
  let(:base) { "/app/organisations/#{organisation_id}/rewards" }
  let(:program) do
    PB::RewardProgram.new(id: "p-1", kind: "STAMPS", currency: "USD", every: 10, reward_amount_minor: 450,
                          min_purchase_minor: 300, expiry_months: 12)
  end
  let(:results) do
    PB::GetRewardsResponse.new(program:, members: 40, returning_members: 25, visits: 210, outstanding: usd(900),
                               sales: usd(94_500), repeat_sales: usd(80_000), cost: usd(4_500), fees_saved: usd(7_560),
                               weeks: [PB::RewardWeek.new(starts_on: "2026-12-28", repeat_sales_minor: 20_000, cost_minor: 900)])
  end
  let(:terms) { { kind: "stamps", currency: "usd", every: 10, reward_amount: 450, min_purchase: 300, expiry_months: 12 } }

  def usd(amount_minor) = PB::Money.new(amount_minor:, currency: "USD")

  before do
    CoreClient.stub!(rewards: rewards_stub, billing: billing_stub)
    rates = PB::Rates.new(card_fee_bps: 330, card_fee_fixed: 30, wallet_fee_bps: 150)
    allow(billing_stub).to receive(:get_billing).and_return(PB::Billing.new(rates:))
    allow(rewards_stub).to receive(:get_rewards).with(PB::GetRewardsRequest.new(merchant_id:), any_args).and_return(results)
    allow(rewards_stub).to receive_messages(set_reward_program: program, end_reward_program: PB::EndRewardProgramResponse.new)
    sign_in_as(:owner)
    member_of_organisation(:owner, permissions: %w[business.view account.manage])
  end

  it "shows the terms, how they are doing and the shop's rates" do
    get base, headers: session_headers
    expect(json).to include("members" => 40, "returning_members" => 25,
                            "outstanding" => { "amount_minor" => 900, "currency" => "USD" },
                            "rates" => { "card" => { "bps" => 330, "fixed" => 30 }, "wallet" => { "bps" => 150, "fixed" => 0 } })
    expect(json["program"]).to include("kind" => "stamps", "every" => 10, "reward_amount" => 450, "percent_bps" => nil)
    expect(json["last_30_days"]).to include("visits" => 210, "cost" => { "amount_minor" => 4_500, "currency" => "USD" })
    expect(json["weeks"]).to eq([{ "starts_on" => "2026-12-28", "repeat_sales_minor" => 20_000, "cost_minor" => 900 }])
  end

  it "keeps what the shop earns from a cashier" do
    member_of_organisation(:cashier, permissions: %w[till.sell])
    get base, headers: session_headers
    expect(response).to have_http_status(:forbidden)
    expect(rewards_stub).not_to have_received(:get_rewards)
  end

  it "says when rewards are off" do
    results.program = nil
    get base, headers: session_headers
    expect(json["program"]).to be_nil
  end

  it "starts rewards and stops them, and notes who did" do
    put base, params: terms, headers: session_headers
    expect(response).to have_http_status(:ok)
    expect(rewards_stub).to have_received(:set_reward_program) do |request, **|
      expect(request).to have_attributes(merchant_id:, actor: start_with("user:"))
      expect(request.program).to have_attributes(kind: "STAMPS", currency: "USD", every: 10, reward_amount_minor: 450,
                                                 percent_bps: 0)
    end
    delete base, headers: session_headers
    expect(response).to have_http_status(:ok)
    %w[rewards.changed rewards.stopped].each do |action|
      expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action:), any_args)
    end
  end

  it "passes on what is wrong with the terms" do
    put base, params: terms.merge(every: "ten"), headers: session_headers
    expect([response.status, json.dig("error", "param")]).to eq([400, "every"])
    allow(rewards_stub).to receive(:set_reward_program)
      .and_raise(GRPC::InvalidArgument.new("every must be 2 to 50", { "error-code" => "parameter_invalid" }))
    put base, params: terms.merge(every: 99), headers: session_headers
    expect([response.status, json.dig("error", "message")]).to eq([400, "every must be 2 to 50"])
  end

  it "lets everyone who sees the business look, and only owners and admins change" do
    member_of_organisation(:viewer)
    get base, headers: session_headers
    expect(response).to have_http_status(:ok)
    put base, params: terms, headers: session_headers
    expect(response).to have_http_status(:forbidden)
    delete base, headers: session_headers
    expect(response).to have_http_status(:forbidden)
  end

  it "never reaches a merchant outside the organisation" do
    get base, params: { merchant_id: SecureRandom.uuid }, headers: session_headers
    expect(response).to have_http_status(:not_found)
    put "/app/organisations/#{SecureRandom.uuid}/rewards", params: terms, headers: session_headers
    expect(response).to have_http_status(:not_found)
    expect(rewards_stub).not_to have_received(:set_reward_program)
  end
end
