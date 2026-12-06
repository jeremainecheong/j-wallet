# frozen_string_literal: true

require "rails_helper"

RSpec.describe RefundWorkflows do
  let(:client) { instance_double(Temporalio::Client) }
  let(:refund) do
    PB::Refund.new(id: "r-1", amount: PB::Money.new(amount_minor: 500, currency: "USD"), reason: "duplicate",
                   stripe_payment_intent_id: "pi_1", payment_type: "CARD", status: :REFUND_STATUS_PENDING)
  end

  before { PaymentWorkflows.client = client }
  after { PaymentWorkflows.client = nil }

  it "starts RefundWorkflow with the contract input and id" do
    allow(client).to receive(:start_workflow)
    expect(described_class.start(refund)).to be(true)
    expect(client).to have_received(:start_workflow).with(
      "RefundWorkflow",
      { "refund_id" => "r-1", "payment_intent_id" => "pi_1", "amount_minor" => 500, "currency" => "USD",
        "reason" => "duplicate" },
      id: "refund-r-1", task_queue: "jwallet-core",
      id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY
    )
  end

  it "treats an existing workflow as started" do
    allow(client).to receive(:start_workflow)
      .and_raise(Temporalio::Error::WorkflowAlreadyStartedError.new(workflow_id: "refund-r-1", workflow_type: "RefundWorkflow",
                                                                    run_id: "x"))
    expect(described_class.start(refund)).to be(false)
  end

  it "only needs a workflow for pending card refunds" do
    expect(described_class.needs_workflow?(refund)).to be(true)
    expect(described_class.needs_workflow?(PB::Refund.new(payment_type: "WALLET", status: :REFUND_STATUS_SUCCEEDED))).to be(false)
    expect(described_class.needs_workflow?(PB::Refund.new(payment_type: "CARD", status: :REFUND_STATUS_SUCCEEDED))).to be(false)
  end
end
