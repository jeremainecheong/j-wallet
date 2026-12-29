# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities::CreateRefund do
  subject(:activity) { described_class.new(client:) }

  let(:refunds) { instance_double(Stripe::RefundService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, refunds:)) }
  let(:refund_id) { "6a1d1f9e-3c1b-4f45-8a0e-0c6f3c1d2b7a" }
  let(:input) { { "refund_id" => refund_id, "payment_intent_id" => "pi_1", "amount_minor" => 500 } }

  before { stripe_has }

  def stripe_refund(status: "succeeded", id: "re_1", ours: refund_id)
    Stripe::Refund.construct_from({ id:, object: "refund", status:, amount: 500, currency: "usd",
                                    payment_intent: "pi_1", metadata: { jwallet_refund_id: ours } })
  end

  # The refunds Stripe already lists for the PaymentIntent.
  def stripe_has(*existing)
    page = Stripe::ListObject.construct_from({ object: "list", data: existing, has_more: false, url: "/v1/refunds" })
    allow(refunds).to receive(:list).with({ payment_intent: "pi_1", limit: 100 }, {}).and_return(page)
  end

  it "refunds the PaymentIntent with a key and metadata derived from core's refund id" do
    allow(refunds).to receive(:create).and_return(stripe_refund(status: "pending"))

    expect(activity.execute(input)).to include("id" => "re_1", "status" => "pending")
    expect(refunds).to have_received(:create).with(
      { payment_intent: "pi_1", amount: 500, metadata: { jwallet_refund_id: refund_id } },
      { idempotency_key: "refund-#{refund_id}" }
    )
  end

  it "returns the refund it already made, however long ago, instead of refunding twice" do
    stripe_has(stripe_refund(id: "re_other", ours: "another-refund"), stripe_refund(id: "re_mine"))
    allow(refunds).to receive(:create)

    expect(activity.execute(input)).to include("id" => "re_mine")
    expect(refunds).not_to have_received(:create)
  end

  it "passes Stripe's refund reason when given" do
    allow(refunds).to receive(:create).and_return(stripe_refund)
    activity.execute(input.merge("reason" => "requested_by_customer"))
    expect(refunds).to have_received(:create).with(hash_including(reason: "requested_by_customer"), anything)
  end

  it "fails without retry when Stripe refuses the refund" do
    allow(refunds).to receive(:create).and_raise(
      stripe_error(Stripe::InvalidRequestError, 400, { type: "invalid_request_error", code: "charge_already_refunded" })
    )
    expect { activity.execute(input) }.to raise_error(Temporalio::Error::ApplicationError) { |error|
      expect(error).to have_attributes(type: "StripeInvalidRequest", non_retryable: true)
    }
  end
end
