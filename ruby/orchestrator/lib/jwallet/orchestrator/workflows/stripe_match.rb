# frozen_string_literal: true

require "temporalio/error"
require "temporalio/workflow"
require_relative "../activities/recon"

module Jwallet
  module Orchestrator
    module Workflows
      # Asks the Python recon worker to reconcile J-Wallet against Stripe
      # (captures, refunds, transfers and payouts against Stripe's balance
      # transactions and payouts) and waits for the answer. Started on a
      # schedule (bin/schedules). The run's window is left empty, so the worker
      # checks the last 7 days; Stripe pages it already read are served from
      # its mirror, so frequent runs cost few Stripe reads. Findings are open
      # rows in recon.exceptions; nothing is corrected automatically.
      class StripeMatch < Temporalio::Workflow::Definition
        ACTIVITY = { start_to_close_timeout: 30 }.freeze
        POLL_DELAYS = [2, 5, 10, 30].freeze
        MAX_POLL_DELAY = 60
        GIVE_UP_AFTER = 30 * 60
        FINISHED = %w[DONE FAILED].freeze

        def execute
          key = "stripe_match:#{Temporalio::Workflow.info.workflow_id}"
          run_id = Temporalio::Workflow.execute_activity(Activities::Recon::Enqueue, "stripe_match", key, **ACTIVITY)
          result = wait_for(run_id)
          if result["status"] == "FAILED"
            raise Temporalio::Error::ApplicationError.new("stripe match run #{run_id} failed: #{result['error']}",
                                                          non_retryable: true)
          end

          { "run_id" => run_id, "exceptions" => result["exceptions"], "clean" => result["exceptions"].zero? }
        end

        private

        def wait_for(run_id)
          waited = 0
          attempt = 0
          loop do
            result = Temporalio::Workflow.execute_activity(Activities::Recon::Status, run_id, **ACTIVITY)
            return result if FINISHED.include?(result["status"])

            if waited >= GIVE_UP_AFTER
              raise Temporalio::Error::ApplicationError.new("stripe match run #{run_id} not finished after #{waited}s",
                                                            non_retryable: true)
            end

            delay = POLL_DELAYS.fetch(attempt, MAX_POLL_DELAY)
            Temporalio::Workflow.sleep(delay)
            waited += delay
            attempt += 1
          end
        end
      end
    end
  end
end
