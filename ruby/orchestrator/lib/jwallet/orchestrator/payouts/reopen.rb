# frozen_string_literal: true

require "temporalio/activity"
require "temporalio/client"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Payouts
      # Hands Stripe's event to a payout's workflow, starting the workflow from
      # where the payout stands if it has ended. Workflow code cannot
      # signal-with-start, so the event router does it through this activity.
      class Reopen < Temporalio::Activity::Definition
        activity_name "ReopenPayout"

        def initialize(client: nil)
          super()
          @client = client
        end

        # input: payout_id, workflow_id, event
        def execute(input)
          workflow_id = input.fetch("workflow_id")
          start = Temporalio::Client::WithStartWorkflowOperation.new(
            "PayoutWorkflow", input.slice("payout_id"), id: workflow_id, task_queue: TASK_QUEUE
          )
          client.signal_with_start_workflow("stripe_event", input.fetch("event"), start_workflow_operation: start)
          workflow_id
        end

        private

        def client = @client || Orchestrator.temporal_client
      end
    end
  end
end
