# frozen_string_literal: true

RSpec.describe "Disputes API", type: :request do
  let(:disputes_stub) { instance_double(PB::DisputesService::Stub) }
  let(:dispute_id) { "88888888-8888-4888-8888-888888888888" }
  let(:payment_id) { "55555555-5555-4555-8555-555555555555" }

  def dispute(merchant: merchant_id, status: "NEEDS_RESPONSE", evidence: {}, submitted_at: "", disposition: "")
    PB::Dispute.new(
      id: dispute_id, stripe_dispute_id: "dp_1", payment_id:, merchant_id: merchant, reason: "fraudulent",
      amount: PB::Money.new(amount_minor: 5_000, currency: "USD"), status:, disposition:, evidence:,
      evidence_due_by: "2026-12-13T14:00:00Z", evidence_submitted_at: submitted_at, opened_at: "2026-12-06T14:00:00Z",
      movements: [PB::DisputeMovement.new(kind: "HOLD", amount: PB::Money.new(amount_minor: 5_000, currency: "USD"))]
    )
  end

  before do
    CoreClient.stub!(disputes: disputes_stub)
    allow(disputes_stub).to receive(:get_dispute).and_return(PB::GetDisputeResponse.new(dispute: dispute))
    allow(DisputeWorkflows).to receive_messages(submit_evidence: true, accept: true)
  end

  it "lists the merchant's disputes" do
    allow(disputes_stub).to receive(:list_disputes).and_return(PB::ListDisputesResponse.new(disputes: [dispute], has_more: true))

    get "/v1/disputes?limit=1", headers: auth_headers

    expect(json).to include("object" => "list", "has_more" => true)
    expect(json["data"].first).to include(
      "id" => dispute_id, "object" => "dispute", "payment" => payment_id, "amount" => 5_000, "currency" => "usd",
      "status" => "needs_response", "disposition" => nil, "created" => Time.utc(2026, 12, 6, 14).to_i,
      "funds_movements" => [{ "kind" => "hold", "amount" => 5_000 }]
    )
    expect(disputes_stub).to have_received(:list_disputes)
      .with(having_attributes(merchant_id:, limit: 1), hash_including(:deadline))
  end

  it "hides another merchant's dispute" do
    allow(disputes_stub).to receive(:get_dispute).and_return(PB::GetDisputeResponse.new(dispute: dispute(merchant: "other")))

    get "/v1/disputes/#{dispute_id}", headers: auth_headers

    expect(response).to have_http_status(:not_found)
  end

  it "saves draft evidence without submitting it" do
    saved = dispute(evidence: { "product_description" => "Box set" })
    allow(disputes_stub).to receive(:save_dispute_evidence).and_return(PB::SaveDisputeEvidenceResponse.new(dispute: saved))

    post "/v1/disputes/#{dispute_id}", params: { evidence: { product_description: "Box set" } },
                                       headers: auth_headers("Idempotency-Key" => "ev-1")

    expect(json).to include("evidence" => { "product_description" => "Box set" })
    expect(json["evidence_details"]).to include("has_evidence" => true, "submitted_at" => nil)
    expect(disputes_stub).to have_received(:save_dispute_evidence).with(
      having_attributes(dispute_id:, idempotency: having_attributes(actor: "merchant:#{merchant_id}", key: "ev-1")),
      hash_including(:deadline)
    )
    expect(DisputeWorkflows).not_to have_received(:submit_evidence)
  end

  it "saves and then asks the dispute workflow to submit" do
    saved = dispute(evidence: { "product_description" => "Box set" })
    allow(disputes_stub).to receive(:save_dispute_evidence).and_return(PB::SaveDisputeEvidenceResponse.new(dispute: saved))

    post "/v1/disputes/#{dispute_id}", params: { evidence: { product_description: "Box set" }, submit: "true" },
                                       headers: auth_headers

    expect(response).to have_http_status(:ok)
    expect(DisputeWorkflows).to have_received(:submit_evidence).with(saved, actor: "merchant:#{merchant_id}")
  end

  it "accepts an open dispute through the workflow" do
    post "/v1/disputes/#{dispute_id}/close", params: { reason: "goods never shipped" }, headers: auth_headers

    expect(response).to have_http_status(:ok)
    expect(DisputeWorkflows).to have_received(:accept)
      .with(having_attributes(id: dispute_id), actor: "merchant:#{merchant_id}", reason: "goods never shipped")
  end

  it "refuses to submit or close a dispute that no longer takes a response" do
    allow(disputes_stub).to receive(:get_dispute).and_return(PB::GetDisputeResponse.new(dispute: dispute(status: "UNDER_REVIEW")))

    post "/v1/disputes/#{dispute_id}", params: { submit: "true" }, headers: auth_headers
    expect(response).to have_http_status(:conflict)
    expect(json.dig("error", "code")).to eq("dispute_not_respondable")

    post "/v1/disputes/#{dispute_id}/close", headers: auth_headers
    expect(response).to have_http_status(:conflict)
    expect(DisputeWorkflows).not_to have_received(:accept)
  end
end
