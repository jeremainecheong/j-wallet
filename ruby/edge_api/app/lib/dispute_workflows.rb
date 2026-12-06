# frozen_string_literal: true

require "temporalio/client"

# Signals DisputeWorkflow (ruby/orchestrator, id "dispute-<stripe_dispute_id>")
# when a merchant asks to submit evidence or accept a dispute. Signal-with-
# start, so a case whose workflow start was lost gets one with the request
# already queued. The workflow calls Stripe and records the answer in core;
# the merchant learns the outcome from dispute.updated / dispute.closed.
module DisputeWorkflows
  WORKFLOW = "DisputeWorkflow"
  TASK_QUEUE = "jwallet-core"

  module_function

  def workflow_id(stripe_dispute_id) = "dispute-#{stripe_dispute_id}"

  def submit_evidence(dispute, actor:) = signal(dispute, "submit_evidence", { "actor" => actor })

  def accept(dispute, actor:, reason: nil) = signal(dispute, "accept", { "actor" => actor, "reason" => reason })

  def signal(dispute, name, payload)
    start = Temporalio::Client::WithStartWorkflowOperation.new(
      WORKFLOW, { "dispute_id" => dispute.id, "stripe_dispute_id" => dispute.stripe_dispute_id },
      id: workflow_id(dispute.stripe_dispute_id), task_queue: TASK_QUEUE
    )
    client.signal_with_start_workflow(name, payload, start_workflow_operation: start)
    true
  end

  # One Temporal client for edge_api, shared with PaymentWorkflows.
  def client = PaymentWorkflows.client
end
