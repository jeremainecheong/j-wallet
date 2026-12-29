# frozen_string_literal: true

require "temporalio/client"

module Jwallet
  module Demo
    # Temporal's side of starting over: schedules rest while history is
    # written, and workflows that belong to the old world end.
    class Schedules
      NOTE = "demo world is being rebuilt"

      def self.connect(address = ENV.fetch("TEMPORAL_ADDRESS", nil), log: ->(message) { warn message })
        new(Temporalio::Client.connect(address, "default"), log:) if address
      rescue Temporalio::Error => e
        log.call("demo: Temporal is not reachable (#{e.message}); going on without it")
        nil
      end

      def initialize(client, log:)
        @client = client
        @log = log
      end

      def pause
        attempt { each_schedule { |handle| handle.pause(note: NOTE) } }
        attempt do
          @client.list_workflows("ExecutionStatus = 'Running'").each do |workflow|
            attempt { @client.workflow_handle(workflow.id).terminate(NOTE) }
          end
        end
      end

      def resume = attempt { each_schedule { |handle| handle.unpause(note: "demo world is ready") } }

      private

      def each_schedule = @client.list_schedules.each { |s| yield @client.schedule_handle(s.id) }

      def attempt
        yield
      rescue Temporalio::Error => e
        @log.call("demo: Temporal: #{e.message}")
      end
    end
  end
end
