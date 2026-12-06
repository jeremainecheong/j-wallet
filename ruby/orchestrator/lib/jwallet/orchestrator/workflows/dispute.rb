# frozen_string_literal: true

require "time"
require "timeout"
require "temporalio/error"
require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Workflows
      # Runs one dispute case from Stripe's first event until Stripe closes it.
      #
      # Started (or signalled) by the Stripe event router with id
      # "dispute-<stripe_dispute_id>". Core keeps the case and books its money;
      # this workflow calls Stripe for the merchant's side and watches the
      # evidence deadline:
      #
      #   due_by - 2 days    timeline note "evidence_due_soon"
      #   due_by - 1 hour    submits the draft evidence if there is any,
      #                      otherwise notes "evidence_deadline_missed"
      #                      (Stripe then decides against the merchant)
      #   every day          re-reads the dispute from Stripe, in case a
      #                      webhook was lost
      #
      # Signals: stripe_event {stripe_event_id, type} (core already applied it),
      # submit_evidence {actor}, accept {actor, reason}.
      # Query: state (the case as core last returned it, plus last_error).
      class Dispute < Temporalio::Workflow::Definition
        workflow_name "DisputeWorkflow"

        CLOSED = %w[WON LOST WARNING_CLOSED].freeze
        RESPONDABLE = %w[NEEDS_RESPONSE WARNING_NEEDS_RESPONSE].freeze
        REMIND_BEFORE = 2 * 24 * 3600
        SUBMIT_BEFORE = 3600
        POLL = 24 * 3600
        SYSTEM = "system:dispute-workflow"

        STRIPE_RETRY = Temporalio::RetryPolicy.new(
          initial_interval: 1, backoff_coefficient: 2.0, max_interval: 60,
          non_retryable_error_types: %w[StripeInvalidRequest StripeIdempotencyMismatch StripeAuthentication StripePermission]
        )
        CORE_RETRY = Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)

        def initialize
          super
          @events_seen = 0
          @requests = []
          @done = {}
        end

        workflow_query
        def state = @state&.merge("last_error" => @last_error)

        workflow_signal
        def stripe_event(_event = nil)
          @events_seen += 1
        end

        workflow_signal
        def submit_evidence(input = nil)
          @requests << { "action" => "submit", "actor" => actor_of(input) }
        end

        workflow_signal
        def accept(input = nil)
          @requests << { "action" => "accept", "actor" => actor_of(input), "reason" => input.is_a?(Hash) ? input["reason"] : nil }
        end

        def execute(input)
          @state = core("CoreGetDispute", input.slice("dispute_id", "stripe_dispute_id"))
          until closed?
            handle_requests
            handle_deadline
            wait_for_change unless closed? || @requests.any?
          end
          @state
        end

        private

        def actor_of(input) = (input.is_a?(Hash) && input["actor"].to_s != "" ? input["actor"] : "ops")

        def closed? = CLOSED.include?(@state["status"])
        def respondable? = RESPONDABLE.include?(@state["status"]) && @state["evidence_submitted_at"].nil?
        def dispute_ids = @state.slice("dispute_id", "stripe_dispute_id")

        def handle_requests
          while (request = @requests.shift)
            break if closed?

            request["action"] == "accept" ? accept!(request) : submit!(request["actor"])
          end
        end

        def submit!(actor)
          # The merchant saves evidence in core and then asks for submission,
          # so submit what core holds now, not what this workflow last read.
          @state = core("CoreGetDispute", dispute_ids) if Temporalio::Workflow.patched("refresh-before-submit")
          return note("submit_ignored", actor, "status" => @state["status"]) unless respondable?

          answer = stripe("StripeUpdateDispute", dispute_ids.merge("evidence" => @state["evidence"], "submit" => true))
          return unless answer

          @state = core("CoreRecordDisputeSubmission",
                        { "dispute_id" => @state["dispute_id"], "actor" => actor, "dispute" => answer })
        end

        def accept!(request)
          return note("accept_ignored", request["actor"], "status" => @state["status"]) if @state["disposition"]

          answer = stripe("StripeCloseDispute", dispute_ids)
          return unless answer

          @state = core("CoreRecordDisputeAcceptance", { "dispute_id" => @state["dispute_id"], "actor" => request["actor"],
                                                         "reason" => request["reason"], "dispute" => answer })
        end

        def handle_deadline
          due = due_by
          return unless due && respondable?

          now = Temporalio::Workflow.now
          if now >= due - REMIND_BEFORE && once("reminded")
            note("evidence_due_soon", SYSTEM, "evidence_due_by" => @state["evidence_due_by"])
          end
          return unless now >= due - SUBMIT_BEFORE && once("deadline")

          if @state["evidence"].empty?
            note("evidence_deadline_missed", SYSTEM, "evidence_due_by" => @state["evidence_due_by"])
          else
            submit!(SYSTEM)
          end
        end

        # Waits for a signal, the next deadline step or the daily poll.
        def wait_for_change
          seen = @events_seen
          Temporalio::Workflow.timeout(seconds_until_next_step) do
            Temporalio::Workflow.wait_condition { @events_seen > seen || @requests.any? }
          end
          @state = core("CoreGetDispute", dispute_ids) if @events_seen > seen
        rescue Timeout::Error
          poll_stripe
        end

        def seconds_until_next_step
          now = Temporalio::Workflow.now
          steps = [now + POLL]
          if (due = due_by) && respondable?
            steps << (due - REMIND_BEFORE) unless @done["reminded"]
            steps << (due - SUBMIT_BEFORE) unless @done["deadline"]
          end
          (steps.min - now).clamp(1, POLL)
        end

        def poll_stripe
          answer = stripe("StripeRetrieveDispute", dispute_ids)
          @state = core("CoreApplyStripeDispute", { "dispute" => answer }) if answer
        end

        def due_by = @state["evidence_due_by"] && Time.iso8601(@state["evidence_due_by"])

        def once(key)
          return false if @done[key]

          @done[key] = true
        end

        def note(kind, actor, detail = {})
          @state = core("CoreAddDisputeNote", { "dispute_id" => @state["dispute_id"], "kind" => kind, "actor" => actor,
                                                "detail" => detail })
          nil
        end

        # Stripe calls that Stripe rejects for good (for example evidence
        # submitted after the deadline) are noted on the case, not retried.
        def stripe(activity, input)
          Temporalio::Workflow.execute_activity(activity, input, task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30,
                                                                 schedule_to_close_timeout: 3600, retry_policy: STRIPE_RETRY)
        rescue Temporalio::Error::ActivityError => e
          @last_error = e.cause&.message || e.message
          note("stripe_rejected", SYSTEM, "activity" => activity, "error" => @last_error)
          nil
        end

        def core(activity, input)
          Temporalio::Workflow.execute_activity(activity, input, start_to_close_timeout: 30, retry_policy: CORE_RETRY)
        end
      end
    end
  end
end
