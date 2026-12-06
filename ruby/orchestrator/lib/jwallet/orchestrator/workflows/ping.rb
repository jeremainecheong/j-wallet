# frozen_string_literal: true

require "temporalio/workflow"
require_relative "../activities/ping"

module Jwallet
  module Orchestrator
    module Workflows
      class Ping < Temporalio::Workflow::Definition
        def execute(name)
          Temporalio::Workflow.execute_activity(Activities::Ping, name, start_to_close_timeout: 10)
        end
      end
    end
  end
end
