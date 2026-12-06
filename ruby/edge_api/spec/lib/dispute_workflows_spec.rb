# frozen_string_literal: true

require "rails_helper"

RSpec.describe DisputeWorkflows do
  let(:client) { instance_double(Temporalio::Client) }
  let(:dispute) { PB::Dispute.new(id: "case-1", stripe_dispute_id: "dp_1") }

  before do
    PaymentWorkflows.client = client
    allow(client).to receive(:signal_with_start_workflow)
  end

  after { PaymentWorkflows.client = nil }

  it "signals the case's workflow with start, so a lost start still gets the request" do
    described_class.submit_evidence(dispute, actor: "merchant:m-1")

    expect(client).to have_received(:signal_with_start_workflow) do |name, payload, start_workflow_operation:|
      expect([name, payload]).to eq(["submit_evidence", { "actor" => "merchant:m-1" }])
      expect(start_workflow_operation.options).to have_attributes(
        workflow: "DisputeWorkflow", id: "dispute-dp_1", task_queue: "jwallet-core",
        args: [{ "dispute_id" => "case-1", "stripe_dispute_id" => "dp_1" }]
      )
    end
  end
end
