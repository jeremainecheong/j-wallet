# frozen_string_literal: true

require_relative "spec_helper"
require_relative "support/dispute_fakes"
require_relative "../lib/jwallet/orchestrator/activities/disputes"
require_relative "../lib/jwallet/orchestrator/workflows/dispute"
require_relative "../lib/jwallet/orchestrator/workflows/stripe_event"

RSpec.describe Jwallet::Orchestrator::Workflows::Dispute do
  let(:env) { TemporalEnv.env }
  let(:stripe) { DisputeFakes::Stripe.new }
  let(:core) { DisputeFakes::Core.new }
  let(:stripe_dispute_id) { "dp_#{SecureRandom.hex(6)}" }
  let(:activities) { Jwallet::Orchestrator::Activities }

  def core_activities
    [activities::CoreApplyStripeDispute, activities::CoreGetDispute, activities::CoreRecordDisputeSubmission,
     activities::CoreRecordDisputeAcceptance, activities::CoreAddDisputeNote].map { |klass| klass.new(disputes: core) }
  end

  def with_workers(task_queue: "core-#{SecureRandom.uuid}", workflows: [described_class], extra: [], &)
    core_worker = Temporalio::Worker.new(client: env.client, task_queue:, workflows:, activities: core_activities + extra)
    stripe_worker = Temporalio::Worker.new(client: env.client, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
                                           activities: stripe.activities)
    Temporalio::Worker.run_all(core_worker, stripe_worker) { yield core_worker.task_queue }
  end

  def with_workflow(**case_options)
    stripe.open(stripe_dispute_id)
    dispute = core.open_case(stripe_dispute_id, **case_options)
    with_workers do |task_queue|
      handle = env.client.start_workflow(described_class, { "dispute_id" => dispute["dispute_id"] },
                                         id: "dispute-#{stripe_dispute_id}", task_queue:)
      yield handle
    end
  end

  # Stripe decides the case and its webhook reaches core, then the workflow.
  def stripe_decides(handle, status)
    stripe.disputes.fetch(stripe_dispute_id)["status"] = status
    core.apply_stripe_dispute(dispute: stripe.disputes.fetch(stripe_dispute_id), stripe_event_id: "evt_closed")
    handle.signal(:stripe_event, { "stripe_event_id" => "evt_closed", "type" => "charge.dispute.closed" })
  end

  def wait_until(handle)
    100.times do
      state = handle.query(:state)
      return if state && yield(state)

      sleep 0.1
    end
    raise "condition never met: #{handle.query(:state)}"
  end

  it "submits the merchant's evidence on request and ends when Stripe decides" do
    result = with_workflow(evidence: { "product_description" => "Box set" }) do |handle|
      handle.signal(:submit_evidence, { "actor" => "ops:ana" })
      wait_until(handle) { |state| state["status"] == "UNDER_REVIEW" }
      stripe_decides(handle, "won")
      handle.result
    end

    expect(result).to include("status" => "WON", "disposition" => "WON")
    update = stripe.calls.find { |name, input| name == :update && input["stripe_dispute_id"] == stripe_dispute_id }.last
    expect(update).to include("submit" => true, "evidence" => { "product_description" => "Box set" },
                              "stripe_dispute_id" => stripe_dispute_id)
    expect(core.log).to include([:submitted, "ops:ana"])
  end

  it "submits the evidence core holds when asked, even if it was saved after the workflow started" do
    with_workflow do |handle|
      wait_until(handle) { |state| state["status"] == "NEEDS_RESPONSE" }
      core.cases.fetch("case-#{stripe_dispute_id}")["evidence"] = { "customer_name" => "Alex" }
      handle.signal(:submit_evidence, { "actor" => "merchant:m-1" })
      wait_until(handle) { |state| state["status"] == "UNDER_REVIEW" }
      stripe_decides(handle, "won")
      handle.result
    end

    update = stripe.calls.find { |name, _| name == :update }.last
    expect(update["evidence"]).to eq("customer_name" => "Alex")
  end

  it "accepts the dispute through Stripe and records it as accepted" do
    result = with_workflow do |handle|
      handle.signal(:accept, { "actor" => "ops:ana", "reason" => "goods never shipped" })
      handle.result
    end

    expect(result).to include("status" => "LOST", "disposition" => "ACCEPTED")
    expect(stripe.names).to eq([:close])
    expect(core.log).to include([:accepted, "ops:ana", "goods never shipped"])
  end

  it "reminds, then submits the draft evidence just before the deadline" do
    due_in = described_class::SUBMIT_BEFORE + 2
    result = with_workflow(evidence: { "uncategorized_text" => "Delivered" }, due_in:) do |handle|
      wait_until(handle) { |state| state["status"] == "UNDER_REVIEW" }
      stripe_decides(handle, "lost")
      handle.result
    end

    expect(result["status"]).to eq("LOST")
    expect(core.notes).to eq(["evidence_due_soon"])
    expect(core.log).to include([:submitted, described_class::SYSTEM])
  end

  it "notes a missed deadline when there is no evidence to submit" do
    with_workflow(due_in: described_class::SUBMIT_BEFORE + 2) do |handle|
      wait_until(handle) { core.notes.include?("evidence_deadline_missed") }
      stripe_decides(handle, "lost")
      handle.result
    end

    expect(stripe.names).not_to include(:update)
    expect(core.notes).to eq(%w[evidence_due_soon evidence_deadline_missed])
  end

  it "notes a Stripe rejection on the case instead of failing" do
    stripe.reject_updates = true
    with_workflow(evidence: { "uncategorized_text" => "Delivered" }) do |handle|
      handle.signal(:submit_evidence, { "actor" => "ops:ana" })
      wait_until(handle) { |state| state["last_error"] }
      expect(handle.query(:state)).to include("status" => "NEEDS_RESPONSE", "last_error" => "past the evidence deadline")
      stripe_decides(handle, "lost")
      handle.result
    end

    expect(core.notes).to include("stripe_rejected")
  end

  it "holds on to a submission through a Stripe outage" do
    stripe.outage = true
    with_workflow(evidence: { "uncategorized_text" => "Delivered" }) do |handle|
      handle.signal(:submit_evidence, { "actor" => "ops:ana" })
      100.times { stripe.names.count(:update) > 1 ? break : sleep(0.1) }
      stripe.outage = false
      wait_until(handle) { |state| state["status"] == "UNDER_REVIEW" }
      stripe_decides(handle, "won")
      handle.result
    end

    expect(core.log).to include([:submitted, "ops:ana"])
    expect(core.notes).to be_empty
  end

  it "starts the case's workflow from a charge.dispute.created event" do
    stripe.open(stripe_dispute_id)
    event = { "stripe_event_id" => "evt_#{SecureRandom.hex(4)}", "type" => "charge.dispute.created",
              "object_id" => stripe_dispute_id,
              "account" => nil, "object" => stripe.disputes.fetch(stripe_dispute_id) }
    applied = []
    signal = activities::SignalDisputeWorkflow.new(client: env.client)
    workflows = [Jwallet::Orchestrator::Workflows::StripeEvent, described_class]
    with_workers(task_queue: Jwallet::Orchestrator::TASK_QUEUE, workflows:,
                 extra: [signal, Fakes.mark_applied(applied)]) do |queue|
      env.client.execute_workflow(Jwallet::Orchestrator::Workflows::StripeEvent, event,
                                  id: "stripe-event-#{event['stripe_event_id']}", task_queue: queue)
      handle = env.client.workflow_handle("dispute-#{stripe_dispute_id}")
      wait_until(handle) { |state| state["status"] == "NEEDS_RESPONSE" }
      stripe_decides(handle, "won")
      expect(handle.result["status"]).to eq("WON")
    end

    expect(core.log.first).to eq([:apply, event["stripe_event_id"]])
    expect(applied).to eq([event["stripe_event_id"]])
  end
end
