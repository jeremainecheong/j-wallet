# frozen_string_literal: true

require "temporalio/client"

# Starts RefundWorkflow (ruby/orchestrator) for a CARD refund that core has
# committed as PENDING. Wallet refunds complete inside core and need none.
# The id "refund-<refund_id>" makes a second start (a merchant retrying with
# the same Idempotency-Key) a no-op; only a failed workflow is started again.
# A start lost to a Temporal outage is picked up by the refund-sweeper
# schedule in orchestrator, and the merchant can also retry.
module RefundWorkflows
  WORKFLOW = "RefundWorkflow"
  TASK_QUEUE = "jwallet-core"

  module_function

  def workflow_id(refund_id) = "refund-#{refund_id}"

  # Returns true if this call started the workflow.
  def start(refund)
    client.start_workflow(WORKFLOW, input(refund), id: workflow_id(refund.id), task_queue: TASK_QUEUE,
                                                   id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY)
    true
  rescue Temporalio::Error::WorkflowAlreadyStartedError
    false
  end

  def needs_workflow?(refund)
    refund.payment_type == "CARD" && refund.status == :REFUND_STATUS_PENDING
  end

  def input(refund)
    {
      "refund_id" => refund.id, "payment_intent_id" => refund.stripe_payment_intent_id,
      "amount_minor" => refund.amount.amount_minor, "currency" => refund.amount.currency, "reason" => refund.reason
    }
  end

  # One Temporal client for edge_api, shared with PaymentWorkflows.
  def client = PaymentWorkflows.client
end
