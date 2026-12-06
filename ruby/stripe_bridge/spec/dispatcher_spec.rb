# frozen_string_literal: true

require_relative "spec_helper"

RSpec.describe Jwallet::StripeBridge::Dispatcher do
  let(:client) { instance_double(Temporalio::Client, start_workflow: nil) }
  let(:stored) do
    Jwallet::StripeBridge::StoredEvent.new(stripe_event_id: "evt_1", type: "payment_intent.succeeded",
                                           stripe_object_id: "pi_1", account: nil, object: { "id" => "pi_1" })
  end

  it "starts StripeEventWorkflow once per Stripe event" do
    expect(described_class.new(client).dispatch(stored)).to be(true)
    expect(client).to have_received(:start_workflow).with(
      "StripeEventWorkflow", stored.to_input,
      id: "stripe-event-evt_1", task_queue: "jwallet-core",
      id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY
    )
  end

  it "treats an already started workflow as done" do
    allow(client).to receive(:start_workflow).and_raise(
      Temporalio::Error::WorkflowAlreadyStartedError.new(workflow_id: "stripe-event-evt_1",
                                                         workflow_type: "StripeEventWorkflow", run_id: nil)
    )
    expect(described_class.new(client).dispatch(stored)).to be(false)
  end
end
