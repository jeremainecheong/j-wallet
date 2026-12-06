# frozen_string_literal: true

require "json"
require "jwallet/core/disputes_service"

RSpec.describe Jwallet::Core::DisputesService, :db do
  subject(:service) { described_class.new(db:) }

  let(:stripe_dispute_id) { "dp_#{SecureRandom.hex(8)}" }

  def v1 = Jwallet::Core::V1

  def dispute_json(status, balance_transactions: [{ "id" => "txn_1", "amount" => -5_000, "fee" => 1_500 }])
    JSON.generate("id" => stripe_dispute_id, "object" => "dispute", "amount" => 5_000, "currency" => "usd",
                  "charge" => "ch_1", "payment_intent" => nil, "reason" => "product_not_received", "status" => status,
                  "created" => 1_796_550_000, "evidence_details" => { "due_by" => 1_797_400_000 },
                  "balance_transactions" => balance_transactions)
  end

  def apply(status)
    request = v1::ApplyStripeDisputeRequest.new(dispute_json: dispute_json(status), stripe_event_id: "evt_#{SecureRandom.hex(4)}")
    service.apply_stripe_dispute(request, nil).dispute
  end

  it "applies a Stripe dispute and returns the case with its movements" do
    dispute = apply("needs_response")

    expect(dispute).to have_attributes(stripe_dispute_id:, status: "NEEDS_RESPONSE", disposition: "", merchant_id: "",
                                       amount: v1::Money.new(amount_minor: 5_000, currency: "USD"),
                                       evidence_due_by: "2026-12-16T05:46:40Z")
    expect(dispute.movements.map(&:kind)).to contain_exactly("WITHDRAWAL", "FEE")
    found = service.get_dispute(v1::GetDisputeRequest.new(stripe_dispute_id:), nil).dispute
    expect(found.id).to eq(dispute.id)
  end

  it "saves evidence, records submission and acceptance" do
    id = apply("needs_response").id
    saved = service.save_dispute_evidence(
      v1::SaveDisputeEvidenceRequest.new(idempotency: v1::IdempotencyContext.new(actor: "ops", key: SecureRandom.uuid),
                                         dispute_id: id, evidence: { "uncategorized_text" => "Delivered" }), nil
    ).dispute
    expect(saved.evidence.to_h).to eq("uncategorized_text" => "Delivered")

    accepted = service.record_dispute_acceptance(
      v1::RecordDisputeAcceptanceRequest.new(dispute_id: id, actor: "ops", reason: "refund issued",
                                             dispute_json: dispute_json("lost")), nil
    ).dispute
    expect(accepted).to have_attributes(status: "LOST", disposition: "ACCEPTED")
    expect(accepted.closed_at).not_to be_empty
  end

  it "maps errors to gRPC status codes" do
    expect { service.get_dispute(v1::GetDisputeRequest.new(dispute_id: SecureRandom.uuid), nil) }.to raise_error(GRPC::NotFound)
    expect do
      service.apply_stripe_dispute(v1::ApplyStripeDisputeRequest.new(dispute_json: '{"object":"charge"}'), nil)
    end.to raise_error(GRPC::InvalidArgument)

    id = apply("lost").id
    expect do
      service.save_dispute_evidence(
        v1::SaveDisputeEvidenceRequest.new(idempotency: v1::IdempotencyContext.new(actor: "ops", key: SecureRandom.uuid),
                                           dispute_id: id, evidence: {}), nil
      )
    end.to raise_error(GRPC::FailedPrecondition)
  end
end
