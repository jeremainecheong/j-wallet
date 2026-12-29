# frozen_string_literal: true

require "rails_helper"

RSpec.describe "Fraud decisions by staff", type: :request do
  around do |example|
    saved = ENV.fetch("OPS_API_TOKEN", nil)
    ENV["OPS_API_TOKEN"] = "ops-spec-token"
    example.run
  ensure
    ENV["OPS_API_TOKEN"] = saved
  end

  let(:risk) { instance_double(PB::RiskService::Stub) }
  let(:headers) do
    { "Authorization" => "Bearer ops-spec-token", "X-Ops-Session" => "ops_session", "X-Client-Ip" => "203.0.113.9" }
  end
  let(:review_id) { SecureRandom.uuid }

  before { CoreClient.stub!(risk:) }

  def refund(type, status)
    PB::Refund.new(id: SecureRandom.uuid, payment_type: type, status:,
                   amount: PB::Money.new(amount_minor: 40_00, currency: "USD"))
  end

  def decide(**) = post("/ops/risk/reviews/#{review_id}/decision", params: { approve: false, ** }, headers:, as: :json)

  it "passes a decision on with who made it, and sends the card's part of a refund" do
    card = refund("CARD", :REFUND_STATUS_PENDING)
    refunds = [card, refund("WALLET", :REFUND_STATUS_SUCCEEDED)]
    allow(risk).to receive(:decide_risk_review).and_return(PB::DecideRiskReviewResponse.new(status: "DECLINED", refunds:))
    allow(RefundWorkflows).to receive(:start)
    decide(note: "Card owner called", remember: %w[card])
    expect(json).to eq("status" => "DECLINED", "refunded" => 80_00)
    expect(RefundWorkflows).to have_received(:start).with(card).once
    expect(risk).to have_received(:decide_risk_review)
      .with(have_attributes(operator_token: "ops_session", review_id:, approve: false, note: "Card owner called",
                            remember: ["card"], ip: "203.0.113.9"), any_args)
  end

  it "still answers when the card refund cannot be started yet" do
    response_message = PB::DecideRiskReviewResponse.new(status: "DECLINED", refunds: [refund("CARD", :REFUND_STATUS_PENDING)])
    allow(risk).to receive(:decide_risk_review).and_return(response_message)
    allow(RefundWorkflows).to receive(:start).and_raise(IOError)
    decide
    expect(response).to have_http_status(:ok)
  end

  it "says why core refused" do
    { "session_ended" => 401, "not_allowed" => 403, "no_such_review" => 404, "already_decided" => 409 }.each do |code, status|
      allow(risk).to receive(:decide_risk_review).and_raise(GRPC::FailedPrecondition.new("No.", { "error-code" => code }))
      decide
      expect([response.status, json]).to eq([status, { "error" => { "code" => code, "message" => "No." } }])
    end
  end

  it "answers nobody but the web server" do
    post "/ops/risk/entries", params: {}, headers: headers.merge("Authorization" => "Bearer guess"), as: :json
    expect(response).to have_http_status(:unauthorized)
  end

  it "changes nothing in the shared demo" do
    allow(SharedDemo).to receive(:on?).and_return(true)
    decide
    expect(response).to have_http_status(:forbidden)
  end

  it "keeps lists and rules" do
    allow(risk).to receive_messages(
      add_risk_entry: PB::AddRiskEntryResponse.new(id: "e1"), remove_risk_entry: PB::RemoveRiskEntryResponse.new,
      add_risk_rule: PB::AddRiskRuleResponse.new(id: "r1"), remove_risk_rule: PB::RemoveRiskRuleResponse.new,
      try_risk_rule: PB::TryRiskRuleResponse.new(checked: 9, matched: 2, fraud: 1, unchanged: 0,
                                                 matched_amount: PB::Money.new(amount_minor: 5, currency: "USD"))
    )
    post "/ops/risk/entries", params: { kind: "buyer", value: "a@b.example", trust: true }, headers:, as: :json
    expect([response.status, json]).to eq([201, { "id" => "e1" }])
    delete("/ops/risk/entries/e1", headers:)
    expect(response).to have_http_status(:no_content)

    rule = { name: "Large", operation: "transfer", do: "HOLD",
             conditions: [{ signal: "amount", op: "at_least", value: 500_00 }, { signal: "new_device", op: "is", value: true }] }
    post("/ops/risk/rules/try", params: rule, headers:, as: :json)
    expect(json).to include("checked" => 9, "matched" => 2, "fraud" => 1)
    post("/ops/risk/rules", params: rule, headers:, as: :json)
    expect(json).to eq("id" => "r1")
    sent = [have_attributes(signal: "amount", value: 500_00), have_attributes(signal: "new_device", op: "is", value: 1)]
    expect(risk).to have_received(:add_risk_rule)
      .with(have_attributes(rule: have_attributes(action: "HOLD", conditions: match(sent))), any_args)
    delete("/ops/risk/rules/r1", headers:)
    expect(response).to have_http_status(:no_content)
  end
end
