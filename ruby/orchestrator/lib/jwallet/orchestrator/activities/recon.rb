# frozen_string_literal: true

require "temporalio/activity"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Activities
      # Ruby -> Python job handoff (ADR 0004): a recon run is a row in
      # recon.runs that a Python worker claims with FOR UPDATE SKIP LOCKED.
      module Recon
        RUNS = Sequel[:recon][:runs]
        EXCEPTIONS = Sequel[:recon][:exceptions]

        # Queues a run once per idempotency key and returns its id. A retried
        # activity, or a replayed workflow, finds the run it already queued.
        class Enqueue < Temporalio::Activity::Definition
          activity_name "ReconEnqueue"

          def initialize(db: nil)
            super()
            @db = db
          end

          def execute(run_type, idempotency_key)
            db = @db || Orchestrator.db
            db[RUNS].insert_conflict(target: :idempotency_key).insert(run_type:, idempotency_key:)
            db[RUNS].where(idempotency_key:).get(:id)
          end
        end

        # Reports a run's status and, once it is DONE, how many exceptions it
        # raised or still sees (stripe_match keeps one row per open problem
        # across runs and stamps it with the last run that saw it).
        class Status < Temporalio::Activity::Definition
          activity_name "ReconStatus"

          def initialize(db: nil)
            super()
            @db = db
          end

          def execute(run_id)
            db = @db || Orchestrator.db
            run = db[RUNS].where(id: run_id).first or raise ArgumentError, "recon run #{run_id} not found"
            exceptions = db[EXCEPTIONS].where(Sequel.|({ run_id: }, { last_seen_run_id: run_id })).count
            { "status" => run[:status], "error" => run[:error], "exceptions" => exceptions }
          end
        end
      end
    end
  end
end
