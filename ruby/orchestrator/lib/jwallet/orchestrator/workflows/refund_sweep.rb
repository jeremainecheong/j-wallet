# frozen_string_literal: true

require "temporalio/workflow"
require_relative "../../orchestrator"
require_relative "refund"

module Jwallet
  module Orchestrator
    module Workflows
      # Run by the refund-sweeper schedule: restarts RefundWorkflow for card
      # refunds that are still PENDING in core some minutes after creation,
      # in case the caller of CreateRefund lost the start. The workflow id
      # "refund-<refund_id>" makes a start for a running or finished refund a
      # no-op; only a failed workflow is started again.
      class RefundSweep < Temporalio::Workflow::Definition
        workflow_name "RefundSweepWorkflow"

        def execute(input = {})
          pending = Temporalio::Workflow.execute_activity(
            "ListPendingCardRefunds", { "min_age_seconds" => (input || {}).fetch("min_age_seconds", 300) },
            start_to_close_timeout: 60
          )
          started = pending.count { |refund| start(refund) }
          { "pending" => pending.size, "started" => started }
        end

        private

        def start(refund)
          Temporalio::Workflow.start_child_workflow(
            Refund, refund,
            id: "refund-#{refund.fetch('refund_id')}",
            id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY,
            parent_close_policy: Temporalio::Workflow::ParentClosePolicy::ABANDON
          )
          true
        rescue Temporalio::Error::WorkflowAlreadyStartedError
          false
        end
      end
    end
  end
end
