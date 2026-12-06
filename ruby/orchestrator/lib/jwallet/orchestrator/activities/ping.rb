# frozen_string_literal: true

require "temporalio/activity"

module Jwallet
  module Orchestrator
    module Activities
      # Phase 0 smoke test: proves the worker, Temporal and the task queue are wired.
      class Ping < Temporalio::Activity::Definition
        def execute(name) = "pong: #{name}"
      end
    end
  end
end
