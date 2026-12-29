# frozen_string_literal: true

require "temporalio/client"

# Starts PayoutWorkflow (ruby/orchestrator) for a payout a team member asked
# for, after core has committed it. The payout names its own workflow, so a
# second start is a no-op. The money has left the balance by now, so a start
# that Temporal does not answer is not an error for the person: the recovery
# sweep starts the workflow within minutes.
module PayoutWorkflows
  WORKFLOW = "PayoutWorkflow"
  TASK_QUEUE = "jwallet-core"

  module_function

  # Returns true if this call started the workflow.
  def start(payout)
    PaymentWorkflows.client.start_workflow(
      WORKFLOW, { "payout_id" => payout.id }, id: payout.workflow_id, task_queue: TASK_QUEUE,
                                              id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY
    )
    true
  rescue Temporalio::Error::WorkflowAlreadyStartedError
    false
  rescue Temporalio::Error::RPCError => e
    Rails.logger.error("payout workflow not started, left to the recovery sweep: payout=#{payout.id} #{e.class}: #{e.message}")
    false
  end
end
