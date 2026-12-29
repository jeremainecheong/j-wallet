# frozen_string_literal: true

require "jwallet_proto"
require "jwallet/core_stub"
require "temporalio/activity"
require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../orchestrator"

module Jwallet
  module Orchestrator
    # Adds up shops' finished days before anybody opens a report, and queues the
    # reports people get by email. A page works without it, only slower the first time.
    module Reports
      V1 = Jwallet::Core::V1

      # Asks core for one of the two.
      class Ask < Temporalio::Activity::Definition
        activity_name "AskForReports"

        def initialize(stub: nil)
          super()
          @stub = stub
        end

        private

        def stub
          @stub ||= Jwallet::CoreStub.build(V1::ReportsService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
        end

        def deadline = Time.now + 60
      end

      class Build < Ask
        activity_name "BuildReports"

        # Core works for up to twenty seconds at a time. This goes on until core
        # had nothing left to fill them with, or ten minutes have passed: after
        # midnight every shop has a day to add up.
        FULL = 15
        LONGEST = 600

        def execute(_input = nil)
          began = clock
          shops = 0
          loop do
            asked = clock
            shops += stub.build_reports(V1::BuildReportsRequest.new, deadline:).shops
            return { "shops" => shops } if clock - asked < FULL || clock - began > LONGEST

            Temporalio::Activity::Context.current.heartbeat(shops)
          end
        end

        private

        def clock = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      end

      class Send < Ask
        activity_name "SendReportEmails"

        def execute(_input = nil) = { "due" => stub.send_report_emails(V1::SendReportEmailsRequest.new, deadline:).due }
      end

      ACTIVITIES = [Build, Send].freeze

      # Run by the reports schedule. The next run goes on with what is left.
      class Sweep < Temporalio::Workflow::Definition
        workflow_name "ReportsSweep"

        def execute(_input = nil)
          built = ask("BuildReports", seconds: Build::LONGEST + 90, heartbeat_timeout: 90)
          # Workflows started by the version before go on without it.
          Temporalio::Workflow.patched("report-emails") ? built.merge(ask("SendReportEmails")) : built
        end

        private

        def ask(activity, seconds: 90, **)
          Temporalio::Workflow.execute_activity(activity, {}, start_to_close_timeout: seconds,
                                                              retry_policy: Temporalio::RetryPolicy.new(max_attempts: 3), **)
        end
      end

      WORKFLOWS = [Sweep].freeze
    end
  end
end
