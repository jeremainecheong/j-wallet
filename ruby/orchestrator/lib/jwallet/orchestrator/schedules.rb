# frozen_string_literal: true

require "temporalio/client"
require "temporalio/error"
require_relative "../orchestrator"
require_relative "workflows/ledger_integrity"

module Jwallet
  module Orchestrator
    # Temporal schedules owned by the orchestrator. Applying them is
    # idempotent: a schedule that exists is updated to match.
    module Schedules
      Schedule = Temporalio::Client::Schedule

      module_function

      def definitions(ledger_integrity_every: Float(ENV.fetch("LEDGER_INTEGRITY_EVERY_SECONDS", "3600")))
        {
          "ledger-integrity" => Schedule.new(
            action: Schedule::Action::StartWorkflow.new(Workflows::LedgerIntegrity, id: "ledger-integrity",
                                                                                    task_queue: TASK_QUEUE),
            spec: Schedule::Spec.new(intervals: [Schedule::Spec::Interval.new(every: ledger_integrity_every)]),
            # Never run two checks at once; a slow check makes the next one skip.
            policy: Schedule::Policy.new(overlap: Schedule::OverlapPolicy::SKIP)
          )
        }
      end

      def apply(client, schedules = definitions)
        schedules.each do |id, schedule|
          client.create_schedule(id, schedule)
          warn "created schedule #{id}"
        rescue Temporalio::Error::ScheduleAlreadyRunningError
          client.schedule_handle(id).update { Schedule::Update.new(schedule:) }
          warn "updated schedule #{id}"
        end
      end
    end
  end
end
