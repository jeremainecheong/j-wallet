# frozen_string_literal: true

require "temporalio/workflow"
require_relative "payout_workflow"

module Jwallet
  module Orchestrator
    module Payouts
      # Run by the daily-payouts Temporal Schedule (bin/schedules): finds merchants with
      # money available whose own schedule names the day, and starts one PayoutWorkflow per merchant and day.
      # The workflow id makes a second run on the same day a no-op.
      class PayoutScheduleWorkflow < Temporalio::Workflow::Definition
        workflow_name "PayoutScheduleWorkflow"

        def execute(input)
          currency = input.fetch("currency", "USD")
          minimum = input.fetch("minimum_minor", 100)
          date = Temporalio::Workflow.now.utc.strftime("%Y-%m-%d")
          due = Temporalio::Workflow.execute_activity(
            "CoreListDuePayouts", { "currency" => currency, "minimum_minor" => minimum, "date" => date },
            **PayoutWorkflow::CORE_OPTIONS
          )
          started = due.count { |merchant_id| start(merchant_id, currency, minimum, date) }
          { "due" => due.size, "started" => started }
        end

        private

        def start(merchant_id, currency, minimum, date)
          Temporalio::Workflow.start_child_workflow(
            PayoutWorkflow, { "merchant_id" => merchant_id, "currency" => currency, "minimum_minor" => minimum },
            id: PayoutWorkflow.workflow_id(merchant_id, currency, date),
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
