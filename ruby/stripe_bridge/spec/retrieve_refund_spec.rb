# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Activities::RetrieveRefund do
  let(:refunds) { instance_double(Stripe::RefundService) }
  let(:client) { instance_double(Stripe::StripeClient, v1: instance_double(Stripe::V1Services, refunds:)) }

  it "reads the refund without an idempotency key" do
    allow(refunds).to receive(:retrieve)
      .and_return(Stripe::Refund.construct_from({ id: "re_1", object: "refund", status: "succeeded", amount: 500 }))

    result = described_class.new(client:).execute({ "stripe_refund_id" => "re_1" })

    expect(result).to include("id" => "re_1", "status" => "succeeded")
    expect(refunds).to have_received(:retrieve).with("re_1", {}, {})
  end
end
