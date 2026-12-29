# frozen_string_literal: true

require "temporalio/activity"
require "temporalio/client"
require "temporalio/error"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Recovery
      # Base of the sweeps that restart workflows. A subclass says which rows
      # are unfinished (#unfinished) and how to resume one (#resume). Reads
      # only; everything a sweep changes, it changes through a workflow.
      #
      # Input: {min_age_seconds}: how long a row must have sat still, so work
      # that is simply in progress is left alone.
      # Result: {"found" => rows looked at, "resumed" => workflows started or signalled}.
      class Sweeper < Temporalio::Activity::Definition
        PAGE = 500
        # A finished run may be started again too: if core still counts the
        # work as unfinished, whatever that run concluded did not reach core.
        REUSE = Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE

        def initialize(db: nil, client: nil)
          super()
          @db = db
          @client = client
        end

        def execute(input = {})
          counts = { "found" => 0, "resumed" => 0 }
          each_row(Integer((input || {}).fetch("min_age_seconds", 300))) do |row|
            counts["found"] += 1
            counts["resumed"] += 1 if resume(row)
          end
          counts
        end

        # Every unfinished row, page by page. No overall limit: a crowd of
        # rows whose workflows are fine must not hide the one that is stuck.
        def each_row(min_age, &)
          after = nil
          loop do
            scope = unfinished(min_age)
            scope = scope.where(key > after) if after
            page = scope.order(key).limit(self.class::PAGE).all
            page.each(&)
            break if page.size < self.class::PAGE

            after = page.last[:id]
            heartbeat(after)
          end
        end

        private

        # The id column to page by.
        def key = Sequel[:id]

        def older_than(column, seconds) = Sequel[column] < Sequel.lit("now() - ?::INTERVAL", "#{seconds} seconds")

        # Returns true if this call started the workflow, false if one is
        # already running.
        def start(workflow, input, id:)
          client.start_workflow(workflow, input, id:, task_queue: TASK_QUEUE, id_reuse_policy: REUSE)
          true
        rescue Temporalio::Error::WorkflowAlreadyStartedError
          false
        end

        def signal_with_start(workflow, input, signal, payload, id:)
          operation = Temporalio::Client::WithStartWorkflowOperation.new(workflow, input, id:, task_queue: TASK_QUEUE,
                                                                                          id_reuse_policy: REUSE)
          client.signal_with_start_workflow(signal, payload, start_workflow_operation: operation)
          true
        end

        def heartbeat(details)
          Temporalio::Activity::Context.current.heartbeat(details) if Temporalio::Activity::Context.exist?
        end

        def db = @db || Orchestrator.db
        def client = @client || Temporalio::Activity::Context.current.client
      end
    end
  end
end
