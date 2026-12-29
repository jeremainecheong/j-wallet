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

        # Temporal lets one run have 2,000 children on the way, and payouts take days. So a run starts one page of them
        # and the rest is for the next run.
        PAGE = 500

        def execute(input)
          run = { "currency" => "USD", "minimum_minor" => 100, "date" => Temporalio::Workflow.now.utc.strftime("%Y-%m-%d"),
                  "due" => 0, "started" => 0 }.merge(input)
          due = Temporalio::Workflow.execute_activity(
            "CoreListDuePayouts", run.slice("currency", "minimum_minor", "date", "after").merge("limit" => PAGE),
            **PayoutWorkflow::CORE_OPTIONS
          )
          run["due"] += due.size
          run["started"] += due.count do |merchant_id|
            start(merchant_id, *run.values_at("currency", "minimum_minor", "date"))
          end
          raise Temporalio::Workflow::ContinueAsNewError, run.merge("after" => due.last) if due.size == PAGE

          run.slice("due", "started")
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
