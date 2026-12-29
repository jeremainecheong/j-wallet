# frozen_string_literal: true

require "temporalio/retry_policy"
require "timeout"
require "temporalio/workflow"
require_relative "../../orchestrator"
require_relative "../activities/core_refunds"

module Jwallet
  module Orchestrator
    module Workflows
      # Sends one PENDING card refund to Stripe and reports the outcome to core.
      #
      # Core commits the refund (and moves the money to refund_in_transit)
      # before this starts, with id "refund-<refund_id>". The caller of
      # CreateRefund starts it. If that start or a whole run is lost, the
      # recovery sweep starts it again at any later time: StripeCreateRefund
      # looks for a refund J-Wallet already made before it creates one. The
      # workflow ends when Stripe has decided, however long that takes.
      #
      #   create at Stripe --> attach re_ id in core --> succeeded: CompleteCardRefund (done)
      #                                              --> failed or canceled: FailCardRefund (done)
      #                                              --> pending: wait for a refund.* event or a poll
      #   Stripe refuses the create outright --> FailCardRefund (the merchant gets the money back)
      #
      # Input: refund_id, payment_intent_id, amount_minor, currency, reason (optional).
      # Signal: stripe_event {stripe_event_id, type, object}. Query: state.
      class Refund < Temporalio::Workflow::Definition
        workflow_name "RefundWorkflow"
        workflow_query_attr_reader :state

        # Card refunds usually settle in seconds but may stay pending for days.
        POLL = 6 * 3600
        # Stripe reasons accepted on a refund; anything else is left out.
        STRIPE_REASONS = %w[duplicate fraudulent requested_by_customer].freeze

        STRIPE_RETRY = Temporalio::RetryPolicy.new(
          initial_interval: 1, backoff_coefficient: 2.0, max_interval: 300,
          non_retryable_error_types: %w[StripeCardError StripeInvalidRequest StripeIdempotencyMismatch
                                        StripeAuthentication StripePermission]
        )
        CORE_RETRY = Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)

        def initialize
          super
          @state = { "status" => "PENDING", "stripe_refund_id" => nil }
          @events_seen = 0
          @events_read = 0
        end

        workflow_signal
        def stripe_event(_event = nil)
          @events_seen += 1
        end

        def execute(input)
          @refund_id = input.fetch("refund_id")
          @state["refund_id"] = @refund_id

          stripe_refund = create(input)
          return @state unless stripe_refund

          record(core("CoreAttachStripeRefund", "refund_id" => @refund_id, "stripe_refund_id" => stripe_refund["id"]))
          until apply(stripe_refund)
            wait_for_news
            @events_read = @events_seen
            stripe_refund = stripe("StripeRetrieveRefund", "stripe_refund_id" => @state["stripe_refund_id"])
          end
          @state
        end

        private

        # Returns Stripe's refund, or nil when Stripe refused it (recorded as
        # FAILED in core, which returns the money to the merchant).
        def create(input)
          params = input.slice("refund_id", "payment_intent_id", "amount_minor")
          params["reason"] = input["reason"] if STRIPE_REASONS.include?(input["reason"])
          stripe("StripeCreateRefund", params)
        rescue Temporalio::Error::ActivityError => e
          raise unless %w[StripeInvalidRequest StripeCardError].include?(failure_type(e))

          fail_refund("stripe refused: #{e.cause.message}")
          nil
        end

        # Reports a final Stripe status to core. Returns true when done.
        def apply(stripe_refund)
          case stripe_refund["status"]
          when "succeeded"
            record(core("CoreCompleteCardRefund", "refund_id" => @refund_id, "stripe_refund_id" => stripe_refund["id"]))
          when "failed", "canceled"
            fail_refund(stripe_refund["failure_reason"] || stripe_refund["status"])
          else
            return false
          end
          true
        end

        def fail_refund(reason)
          record(core("CoreFailCardRefund", "refund_id" => @refund_id, "failure_reason" => reason.to_s))
        end

        # Waits for a Stripe event about this refund, or POLL seconds in case
        # a webhook was lost. An event that came in after the last read of
        # Stripe began counts (older runs replay without that).
        def wait_for_news
          seen = Temporalio::Workflow.patched("wait-from-last-read") ? @events_read : @events_seen
          Temporalio::Workflow.timeout(POLL) { Temporalio::Workflow.wait_condition { @events_seen > seen } }
        rescue Timeout::Error
          nil
        end

        def record(refund)
          @state["status"] = refund.fetch("status")
          @state["stripe_refund_id"] = refund["stripe_refund_id"] || @state["stripe_refund_id"]
          refund
        end

        # No overall time limit: the money is out of the merchant's balance, and
        # only Stripe's answer can move it on.
        def stripe(activity, input)
          Temporalio::Workflow.execute_activity(activity, input, task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30,
                                                                 retry_policy: STRIPE_RETRY)
        end

        def core(activity, input)
          Temporalio::Workflow.execute_activity(activity, input, start_to_close_timeout: 30, retry_policy: CORE_RETRY)
        end

        def failure_type(error)
          error.cause.is_a?(Temporalio::Error::ApplicationError) ? error.cause.type : nil
        end
      end
    end
  end
end
