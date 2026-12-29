# frozen_string_literal: true

require_relative "spec_helper"
require_relative "../lib/jwallet/orchestrator/workflows/stripe_event"

# Stands in for any workflow that waits for Stripe evidence.
class StripeEvidenceProbe < Temporalio::Workflow::Definition
  workflow_signal
  def stripe_event(event)
    @event = event
  end

  def execute
    Temporalio::Workflow.wait_condition { @event }
    @event
  end
end

RSpec.describe Jwallet::Orchestrator::Workflows::StripeEvent do
  let(:env) { TemporalEnv.env }
  let(:applied) { [] }
  let(:core_events) { [] }
  let(:reopened) { [] }

  def run_event(event, probe_id: nil)
    core_apply = Temporalio::Activity::Definition::Info.new(name: "CoreApplyStripeEvent") do |input|
      core_events << input["stripe_event_id"]
      { "attempt_id" => "att", "status" => "CAPTURED", "payment_intent_id" => "pi_1" }
    end
    reopen = Temporalio::Activity::Definition::Info.new(name: "ReopenPayout") { |input| reopened << input }
    worker = Temporalio::Worker.new(
      client: env.client, task_queue: "core-#{SecureRandom.uuid}",
      workflows: [described_class, StripeEvidenceProbe], activities: [core_apply, reopen, Fakes.mark_applied(applied)]
    )
    worker.run do
      probe = probe_id && env.client.start_workflow(StripeEvidenceProbe, id: probe_id, task_queue: worker.task_queue)
      env.client.execute_workflow(described_class, event, id: "stripe-event-#{event['stripe_event_id']}",
                                                          task_queue: worker.task_queue)
      probe&.result
    end
  end

  def event(type, metadata, id: "evt_#{SecureRandom.hex(4)}")
    { "stripe_event_id" => id, "type" => type, "object_id" => "obj_1", "account" => nil,
      "object" => { "id" => "obj_1", "metadata" => metadata } }
  end

  it "applies a payment_intent event in core, wakes the payment workflow and marks it applied" do
    attempt_id = SecureRandom.uuid
    evt = event("payment_intent.succeeded", { "jwallet_attempt_id" => attempt_id })
    signalled = run_event(evt, probe_id: "card-payment-#{attempt_id}")
    expect(core_events).to eq([evt["stripe_event_id"]])
    expect(signalled).to eq("stripe_event_id" => evt["stripe_event_id"], "type" => "payment_intent.succeeded")
    expect(applied).to eq([evt["stripe_event_id"]])
  end

  it "still marks the event applied when the payment workflow has finished" do
    evt = event("payment_intent.succeeded", { "jwallet_attempt_id" => SecureRandom.uuid })
    run_event(evt)
    expect(applied).to eq([evt["stripe_event_id"]])
  end

  it "ignores payment intents that are not J-Wallet attempts" do
    run_event(event("payment_intent.created", {}))
    expect(core_events).to be_empty
    expect(applied.size).to eq(1)
  end

  it "signals the workflow named in metadata for unrouted events" do
    workflow_id = "transfer-#{SecureRandom.uuid}"
    evt = event("transfer.created", { "jwallet_workflow_id" => workflow_id })
    expect(run_event(evt, probe_id: workflow_id)).to eq(evt)
    expect(applied).to eq([evt["stripe_event_id"]])
  end

  describe "payouts" do
    let(:workflow_id) { "payout-#{SecureRandom.uuid}" }
    let(:metadata) { { "jwallet_workflow_id" => workflow_id, "jwallet_payout_id" => "p-1" } }

    it "signals the payout's workflow while it runs" do
      evt = event("payout.failed", metadata)
      expect(run_event(evt, probe_id: workflow_id)).to eq(evt)
      expect(reopened).to be_empty
    end

    it "reopens a payout the bank returns after its workflow has ended" do
      evt = event("payout.failed", metadata)
      run_event(evt)
      expect(reopened).to eq([{ "payout_id" => "p-1", "workflow_id" => workflow_id, "event" => evt }])
      expect(applied).to eq([evt["stripe_event_id"]])
    end

    it "has nothing to reopen for a payout that was simply paid" do
      run_event(event("payout.paid", metadata))
      expect(reopened).to be_empty
    end
  end

  it "routes by prefix and falls back to workflow metadata" do
    routes = Jwallet::Orchestrator::StripeEvents
    expect(routes.handler_for("payment_intent.succeeded")).to eq(routes::PaymentIntent)
    expect(routes.handler_for("payout.paid")).to eq(routes::Payout)
    expect(routes.handler_for("transfer.created")).to eq(routes::ByWorkflowMetadata)
  end
end
