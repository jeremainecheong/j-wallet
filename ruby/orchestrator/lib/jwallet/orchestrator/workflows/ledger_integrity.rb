# frozen_string_literal: true

require "temporalio/error"
require "temporalio/workflow"
require_relative "../activities/recon"

module Jwallet
  module Orchestrator
    module Workflows
      # Asks the Python recon worker to check the ledger (every balance equals
      # the sum of its postings, every journal sums to zero) and waits for the
      # answer. Started on a schedule (bin/schedules). Findings are written to
      # recon.exceptions by the worker; nothing is corrected automatically.
      # With "ledger_log" it asks whether the ledger is still what was sealed
      # into its log, which reads everything and may take hours.
      class LedgerIntegrity < Temporalio::Workflow::Definition
        ACTIVITY = { start_to_close_timeout: 30 }.freeze
        # Polling backs off from 2s to 60s; a run that is still not finished
        # after this long fails the workflow so the schedule's next run is not
        # hidden behind a stuck one.
        POLL_DELAYS = [2, 5, 10, 30].freeze
        MAX_POLL_DELAY = 60
        GIVE_UP_AFTER = { "ledger_integrity" => 30 * 60, "ledger_log" => 12 * 3600 }.freeze
        FINISHED = %w[DONE FAILED].freeze

        def execute(run_type = "ledger_integrity")
          @run_type = run_type
          key = "#{run_type}:#{Temporalio::Workflow.info.workflow_id}"
          run_id = Temporalio::Workflow.execute_activity(Activities::Recon::Enqueue, run_type, key, **ACTIVITY)
          result = wait_for(run_id)

          if result["status"] == "FAILED"
            raise Temporalio::Error::ApplicationError.new("#{@run_type} run #{run_id} failed: #{result['error']}",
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

            if waited >= GIVE_UP_AFTER.fetch(@run_type)
              raise Temporalio::Error::ApplicationError.new("#{@run_type} run #{run_id} not finished after #{waited}s",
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
