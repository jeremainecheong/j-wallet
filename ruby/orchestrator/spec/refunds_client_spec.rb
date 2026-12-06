# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/refunds_client"

RSpec.describe Jwallet::Orchestrator::RefundsClient do
  # Stands in for the generated request classes, which arrive with core's
  # refunds change.
  before do
    stub_const("Jwallet::Core::V1::CompleteCardRefundRequest", Struct.new(:refund_id, :stripe_refund_id, keyword_init: true))
  end

  let(:refund) { Struct.new(:id, :status, :stripe_refund_id).new("r1", :REFUND_STATUS_SUCCEEDED, "re_1") }

  it "returns core's refund as a Hash" do
    stub = double(complete_card_refund: Struct.new(:refund).new(refund))
    result = described_class.new(stub:).complete_card_refund(refund_id: "r1", stripe_refund_id: "re_1")
    expect(result).to eq("refund_id" => "r1", "status" => "SUCCEEDED", "stripe_refund_id" => "re_1")
  end

  it "turns a FAILED_PRECONDITION from core into a non-retryable activity failure" do
    error = Class.new(StandardError) { def code = 9 }.new("refund is already FAILED")
    stub = double
    allow(stub).to receive(:complete_card_refund).and_raise(error)

    expect { described_class.new(stub:).complete_card_refund(refund_id: "r1", stripe_refund_id: "re_1") }
      .to raise_error(Temporalio::Error::ApplicationError) { |e|
        expect(e).to have_attributes(type: "CoreFailedPrecondition", non_retryable: true)
      }
  end
end
