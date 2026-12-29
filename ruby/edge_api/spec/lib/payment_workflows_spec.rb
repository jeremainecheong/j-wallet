# frozen_string_literal: true

require "rails_helper"

RSpec.describe PaymentWorkflows do
  let(:client) { instance_double(Temporalio::Client) }
  let(:attempt) do
    PB::CardPaymentAttempt.new(attempt_id: "a-1", order_id: "o-1", amount: PB::Money.new(amount_minor: 2_500, currency: "USD"),
                               capture_method: "automatic", stripe_payment_method_id: "pm_card_visa",
                               created_at: "2026-12-29T08:00:00Z")
  end

  before { described_class.client = client }
  after { described_class.client = nil }

  it "starts PaymentWorkflow with an id derived from the attempt" do
    allow(client).to receive(:start_workflow)

    expect(described_class.start(attempt)).to be(true)
    expect(client).to have_received(:start_workflow).with(
      "PaymentWorkflow",
      { "attempt_id" => "a-1", "order_id" => "o-1", "amount_minor" => 2_500, "currency" => "USD",
        "capture_method" => "automatic", "stripe_payment_method_id" => "pm_card_visa",
        "created_at" => "2026-12-29T08:00:00Z" },
      id: "card-payment-a-1", task_queue: "jwallet-core"
    )
  end

  it "passes a top-up's kind and no order to the workflow" do
    allow(client).to receive(:start_workflow)
    topup = PB::CardAttemptToRun.new(attempt_id: "a-2", kind: "topup", amount: PB::Money.new(amount_minor: 900, currency: "USD"),
                                     capture_method: "automatic", stripe_payment_method_id: "pm_card_visa",
                                     created_at: "2026-12-29T08:00:00Z")

    described_class.start(topup)

    expect(client).to have_received(:start_workflow).with(
      "PaymentWorkflow",
      { "attempt_id" => "a-2", "kind" => "topup", "amount_minor" => 900, "currency" => "USD",
        "capture_method" => "automatic", "stripe_payment_method_id" => "pm_card_visa",
        "created_at" => "2026-12-29T08:00:00Z" },
      id: "card-payment-a-2", task_queue: "jwallet-core"
    )
  end

  it "treats an already started workflow as done" do
    allow(client).to receive(:start_workflow)
      .and_raise(Temporalio::Error::WorkflowAlreadyStartedError.new(workflow_id: "card-payment-a-1",
                                                                    workflow_type: "PaymentWorkflow", run_id: "r"))

    expect(described_class.start(attempt)).to be(false)
  end

  describe ".signal" do
    it "signals with start, restarting a failed run but never a completed one" do
      allow(client).to receive(:signal_with_start_workflow)

      expect(described_class.signal(attempt, :capture)).to be(true)
      expect(client).to have_received(:signal_with_start_workflow) do |name, payload, start_workflow_operation:|
        expect([name, payload]).to eq(["capture", {}])
        expect(start_workflow_operation.options).to have_attributes(
          workflow: "PaymentWorkflow", id: "card-payment-a-1", task_queue: "jwallet-core",
          id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY
        )
      end
    end

    it "returns false when the workflow has already finished" do
      allow(client).to receive(:signal_with_start_workflow)
        .and_raise(Temporalio::Error::WorkflowAlreadyStartedError.new(workflow_id: "card-payment-a-1",
                                                                      workflow_type: "PaymentWorkflow", run_id: "r"))
      expect(described_class.signal(attempt, :cancel, { "reason" => "requested_by_customer" })).to be(false)
    end
  end
end
