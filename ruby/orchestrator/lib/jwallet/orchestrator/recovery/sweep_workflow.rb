# frozen_string_literal: true

require "temporalio/error"
require "temporalio/retry_policy"
require "temporalio/workflow"

module Jwallet
  module Orchestrator
    module Recovery
      # Run by the recovery-sweep schedule. Runs every sweep, one after the
      # other, and returns {sweep => {"found", "resumed"}}. A sweep that fails
      # does not stop the ones after it, but the run ends as failed so it shows.
      class SweepWorkflow < Temporalio::Workflow::Definition
        workflow_name "RecoverySweepWorkflow"

        SWEEPS = %w[RecoverCardPayments RecoverRefunds RecoverPayouts RecoverDisputes RecoverFundingPlans ExpireRewards
                    SendShopMessages].freeze

        def execute(input = {})
          failed = []
          counts = SWEEPS.to_h do |sweep|
            [sweep, run(sweep, input || {})]
          rescue Temporalio::Error::ActivityError => e
            failed << "#{sweep}: #{e.cause&.message || e.message}"
            [sweep, nil]
          end
          raise Temporalio::Error::ApplicationError.new(failed.join("; "), counts, non_retryable: true) if failed.any?

          counts
        end

        private

        def run(sweep, input)
          Temporalio::Workflow.execute_activity(
            sweep, { "min_age_seconds" => input.fetch("min_age_seconds", 300) },
            start_to_close_timeout: 600, heartbeat_timeout: 120,
            retry_policy: Temporalio::RetryPolicy.new(initial_interval: 2, max_attempts: 3)
          )
        end
      end
    end
  end
end
