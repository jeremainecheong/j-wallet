# frozen_string_literal: true

require "jwallet_proto"
require "jwallet/core_stub"
require "temporalio/activity"
require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../orchestrator"

module Jwallet
  module Orchestrator
    # Adds up shops' finished days before anybody opens a report. A report
    # works without it, only slower the first time.
    module Reports
      V1 = Jwallet::Core::V1

      class Build < Temporalio::Activity::Definition
        activity_name "BuildReports"

        def initialize(stub: nil)
          super()
          @stub = stub
        end

        def execute(_input = nil)
          @stub ||= Jwallet::CoreStub.build(V1::ReportsService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
          { "shops" => @stub.build_reports(V1::BuildReportsRequest.new, deadline: Time.now + 60).shops }
        end
      end

      ACTIVITIES = [Build].freeze

      # Run by the reports schedule. Core does up to twenty seconds of work at
      # a time; the next run goes on with the rest.
      class Sweep < Temporalio::Workflow::Definition
        workflow_name "ReportsSweep"

        def execute(_input = nil)
          Temporalio::Workflow.execute_activity("BuildReports", {}, start_to_close_timeout: 90,
                                                                    retry_policy: Temporalio::RetryPolicy.new(max_attempts: 3))
        end
      end

      WORKFLOWS = [Sweep].freeze
    end
  end
end
