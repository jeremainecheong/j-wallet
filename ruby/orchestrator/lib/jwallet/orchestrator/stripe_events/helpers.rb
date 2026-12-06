# frozen_string_literal: true

require "temporalio/error"
require "temporalio/workflow"

module Jwallet
  module Orchestrator
    module StripeEvents
      # Shared by handlers. Workflow context only.
      module Helpers
        SIGNAL = "stripe_event"

        module_function

        # Signals a workflow with the event. A workflow that has finished or
        # never existed is not an error: the event's effect is already in core,
        # and the target would only have used the signal to re-read Stripe.
        def signal(workflow_id, event)
          Temporalio::Workflow.external_workflow_handle(workflow_id).signal(SIGNAL, event)
          true
        rescue Temporalio::Error::Failure => e
          Temporalio::Workflow.logger.info("not signalling #{workflow_id}: #{e.message}")
          false
        end

        def metadata(event) = event.dig("object", "metadata") || {}
      end
    end
  end
end
