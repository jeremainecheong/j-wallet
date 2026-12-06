# frozen_string_literal: true

require "temporalio/workflow"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Workflows
      # Runs one buyer identity check through Stripe Identity: creates the
      # verification session once, hands out its hosted URL, and keeps core's
      # view of the check in step with Stripe until it passes, is cancelled,
      # or is superseded by a newer check (the buyer changed their profile).
      #
      # Id: buyer-verification-<check_id>. Each identity.verification_session
      # webhook arrives as signal "stripe_event"; the workflow then re-reads the
      # whole session, so late, duplicate or out-of-order events are harmless.
      # A re-read every few hours covers missed webhooks. A failed attempt
      # (requires_input) keeps the workflow waiting: the buyer may retry on the
      # same session.
      class BuyerVerification < Temporalio::Workflow::Definition
        FINAL_STATUSES = %w[VERIFIED CANCELED].freeze
        RESYNC_EVERY = 6 * 60 * 60
        GIVE_UP_AFTER = 7 * 24 * 60 * 60
        CONTINUE_AS_NEW_AFTER = 200

        CORE = { start_to_close_timeout: 30, retry_policy: Temporalio::RetryPolicy.new(max_interval: 60) }.freeze
        STRIPE = { task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30,
                   retry_policy: Temporalio::RetryPolicy.new(max_interval: 300) }.freeze

        def self.workflow_id(check_id) = "buyer-verification-#{check_id}"

        workflow_query_attr_reader :state

        def initialize
          super
          @pending_events = 0
          @state = { "check_status" => "PENDING", "session_id" => nil }
        end

        # Input: {"check_id", "return_url", "started_at" (set on continue-as-new)}.
        def execute(input)
          @check_id = input.fetch("check_id")
          started_at = input["started_at"] || Temporalio::Workflow.now.to_f
          @session_id = @state["session_id"] = ensure_session(input.fetch("return_url"))
          sync
          CONTINUE_AS_NEW_AFTER.times do
            return @state if done?
            return @state.merge("gave_up" => true) if Temporalio::Workflow.now.to_f - started_at > GIVE_UP_AFTER

            wait_for_event
            sync
          end
          raise Temporalio::Workflow::ContinueAsNewError.new(
            { "check_id" => @check_id, "return_url" => input.fetch("return_url"), "started_at" => started_at }
          )
        end

        workflow_signal
        def stripe_event(_event)
          @pending_events += 1
        end

        # Returns {"url", "check_status"}: the session's hosted page while the
        # buyer still has to submit, else url nil. URLs are short lived, so one
        # is read per request.
        workflow_update
        def verification_link(_input = nil)
          Temporalio::Workflow.wait_condition { @session_id }
          read = Temporalio::Workflow.execute_activity("StripeRetrieveVerificationSession",
                                                       { "session_id" => @session_id }, **STRIPE)
          { "url" => read["url"], "check_status" => @state["check_status"] }
        end

        private

        def ensure_session(return_url)
          request = core("CoreGetVerificationRequest", @check_id)
          return request["session_id"] unless request["session_id"].to_s.empty?

          workflow_id = self.class.workflow_id(@check_id)
          created = Temporalio::Workflow.execute_activity(
            "StripeCreateVerificationSession", request.merge("workflow_id" => workflow_id, "return_url" => return_url),
            **STRIPE
          )
          core("CoreRecordVerificationSession", { "check_id" => @check_id, "session_id" => created.fetch("session_id") })
          created.fetch("session_id")
        end

        def sync
          @pending_events = 0
          read = Temporalio::Workflow.execute_activity("StripeRetrieveVerificationSession",
                                                       { "session_id" => @session_id }, **STRIPE)
          identity = core("CoreApplyVerificationSnapshot", read.slice("snapshot", "observed_at"))
          @state = identity.merge("session_id" => @session_id, "superseded" => identity["check_id"] != @check_id)
        end

        def done? = @state["superseded"] || FINAL_STATUSES.include?(@state["check_status"])

        def wait_for_event
          Temporalio::Workflow.timeout(RESYNC_EVERY) { Temporalio::Workflow.wait_condition { @pending_events.positive? } }
        rescue Timeout::Error
          nil
        end

        def core(activity, input) = Temporalio::Workflow.execute_activity(activity, input, **CORE)
      end
    end
  end
end
