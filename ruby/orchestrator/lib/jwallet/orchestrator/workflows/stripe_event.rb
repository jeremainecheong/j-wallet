# frozen_string_literal: true

require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../stripe_events"

module Jwallet
  module Orchestrator
    module Workflows
      # Applies one stored Stripe webhook event. stripe_bridge starts it with
      # id "stripe-event-<evt_id>" and reuse allowed only after a failure, so a
      # successful run happens at most once per event. When the handler is done
      # the event is marked applied and the bridge's sweeper leaves it alone.
      class StripeEvent < Temporalio::Workflow::Definition
        workflow_name "StripeEventWorkflow"

        def execute(event)
          StripeEvents.handler_for(event.fetch("type")).call(event)
          Temporalio::Workflow.execute_activity(
            "MarkStripeEventApplied", event.fetch("stripe_event_id"),
            start_to_close_timeout: 30,
            retry_policy: Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)
          )
          nil
        end
      end
    end
  end
end
