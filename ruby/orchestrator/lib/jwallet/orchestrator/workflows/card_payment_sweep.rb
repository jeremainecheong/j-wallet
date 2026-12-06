# frozen_string_literal: true

require "temporalio/workflow"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Workflows
      # Run by the card-payment-sweeper schedule; see
      # Activities::SweepCardPayments for the rules.
      class CardPaymentSweep < Temporalio::Workflow::Definition
        workflow_name "CardPaymentSweepWorkflow"

        def execute(input = {})
          Temporalio::Workflow.execute_activity(
            "SweepCardPayments", { "min_age_seconds" => (input || {}).fetch("min_age_seconds", 300) },
            start_to_close_timeout: 300
          )
        end
      end
    end
  end
end
