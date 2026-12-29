# frozen_string_literal: true

require "grpc"
require "json"
require "jwallet_proto"
require "net/http"
require "temporalio/activity"
require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../orchestrator"

module Jwallet
  module Orchestrator
    # Feeds the public status page: a scheduled workflow (bin/schedules) that
    # knocks on our own front doors, asks the alert manager what is firing and
    # hands both to core, which adds what it sees in the database.
    #
    #   STATUS_PROBES="edge_api=http://edge-api:3001/up,web=http://web:3000/up"
    #   STATUS_ALERTMANAGER_URL=http://alertmanager:9093   (optional)
    module StatusChecks
      V1 = Jwallet::Core::V1
      # A door slower than this is as good as closed.
      PATIENCE = 5
      UNREACHABLE = [SystemCallError, SocketError, IOError, Timeout::Error, Net::ProtocolError, OpenSSL::SSL::SSLError].freeze

      class << self
        attr_writer :stub

        def stub
          @stub ||= Jwallet::CoreStub.build(V1::StatusService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
        end

        # {"edge_api" => "http://edge-api:3001/up"}
        def doors(text = ENV.fetch("STATUS_PROBES", "")) = text.split(",").to_h { it.strip.split("=", 2) }

        def get(url)
          uri = URI(url)
          Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: PATIENCE, read_timeout: PATIENCE,
                                              max_retries: 0) { it.get(uri.request_uri) }
        end
      end

      # Returns {troubled: [names of parts]}.
      class Check < Temporalio::Activity::Definition
        activity_name "StatusCheck"

        def execute
          request = V1::RecordStatusCheckRequest.new(probes:, alerts:)
          { "troubled" => StatusChecks.stub.record_status_check(request, deadline: Time.now + 15).troubled.to_a }
        end

        private

        def probes
          StatusChecks.doors.map { |name, url| Thread.new { V1::StatusProbe.new(name:, ok: open?(url)) } }.map(&:value)
        end

        def open?(url)
          StatusChecks.get(url).code.to_i < 400
        rescue *UNREACHABLE
          false
        end

        # Without the alert manager the page still has the other two sources.
        def alerts
          base = ENV.fetch("STATUS_ALERTMANAGER_URL", "")
          return [] if base.empty?

          answer = StatusChecks.get("#{base}/api/v2/alerts?active=true&silenced=false&inhibited=false")
          JSON.parse(answer.body).map do |alert|
            labels = alert.fetch("labels")
            V1::FiringAlert.new(name: labels["alertname"], severity: labels["severity"].to_s, service: labels["service"].to_s)
          end.uniq
        rescue *UNREACHABLE, JSON::ParserError, KeyError, NoMethodError, TypeError => e
          Temporalio::Activity::Context.current.logger.warn("alert manager did not answer: #{e.class}")
          []
        end
      end

      # The next check is a minute away, so a failed one is tried only a few times.
      class CheckWorkflow < Temporalio::Workflow::Definition
        workflow_name "StatusCheck"

        def execute
          Temporalio::Workflow.execute_activity(Check, start_to_close_timeout: 30, schedule_to_close_timeout: 50,
                                                       retry_policy: Temporalio::RetryPolicy.new(max_attempts: 3))
        end
      end

      WORKFLOWS = [CheckWorkflow].freeze
      ACTIVITIES = [Check].freeze
    end
  end
end
