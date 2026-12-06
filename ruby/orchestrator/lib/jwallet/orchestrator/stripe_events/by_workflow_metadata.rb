# frozen_string_literal: true

require_relative "helpers"

module Jwallet
  module Orchestrator
    module StripeEvents
      # Default route: a Stripe object created with metadata
      # jwallet_workflow_id (transfers, payouts, accounts) signals that
      # workflow with the whole event. Anything else is only recorded.
      module ByWorkflowMetadata
        def self.call(event)
          workflow_id = Helpers.metadata(event)["jwallet_workflow_id"]
          Helpers.signal(workflow_id, event) if workflow_id
        end
      end
    end
  end
end
