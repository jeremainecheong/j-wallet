# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities::UpdateDispute do
  let(:disputes) { instance_double(Stripe::DisputeService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, disputes:)) }
  let(:dispute_id) { "6f1c2f1e-1d43-4a3b-9b1f-5b8a3e0c2d11" }
  let(:stripe_dispute) { Stripe::Dispute.construct_from(id: "dp_1", object: "dispute", status: "under_review", amount: 5000) }

  it "submits evidence with a key derived from the case" do
    allow(disputes).to receive(:update).and_return(stripe_dispute)
    activity = described_class.new(client:)

    result = activity.execute("dispute_id" => dispute_id, "stripe_dispute_id" => "dp_1",
                              "evidence" => { "product_description" => "Box set" }, "submit" => true)

    expect(result).to include("id" => "dp_1", "status" => "under_review")
    expect(disputes).to have_received(:update).with(
      "dp_1", { evidence: { "product_description" => "Box set" },
                submit: true }, { idempotency_key: "#{dispute_id}:evidence:submit" }
    )
  end

  it "closes (accepts) a dispute once per case" do
    allow(disputes).to receive(:close).and_return(stripe_dispute)
    Jwallet::StripeBridge::Activities::CloseDispute.new(client:).execute("dispute_id" => dispute_id,
                                                                         "stripe_dispute_id" => "dp_1")
    expect(disputes).to have_received(:close).with("dp_1", {}, { idempotency_key: "#{dispute_id}:close" })
  end

  it "fails without retry when Stripe rejects the update" do
    allow(disputes).to receive(:update).and_raise(
      stripe_error(Stripe::InvalidRequestError, 400, { type: "invalid_request_error", code: "resource_missing" })
    )
    activity = described_class.new(client:)
    expect { activity.execute("dispute_id" => dispute_id, "stripe_dispute_id" => "dp_x", "submit" => true) }
      .to raise_error(Temporalio::Error::ApplicationError) { |e| expect(e).to have_attributes(type: "StripeInvalidRequest", non_retryable: true) }
  end

  it "is registered with the bridge worker" do
    expect(Jwallet::StripeBridge::Activities::ALL).to include(described_class,
                                                              Jwallet::StripeBridge::Activities::CloseDispute,
                                                              Jwallet::StripeBridge::Activities::RetrieveDispute)
  end
end
