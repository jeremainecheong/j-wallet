# frozen_string_literal: true

require "json"
require "temporalio/retry_policy"
require "timeout"
require "temporalio/workflow"
require_relative "../../orchestrator"
require_relative "../activities/core_payments"

module Jwallet
  module Orchestrator
    module Workflows
      # Drives one card payment attempt through Stripe.
      #
      # Core commits the attempt (a durable id) before this starts, with id
      # "card-payment-<attempt_id>". The workflow calls Stripe through the
      # bridge's activities, hands every PaymentIntent it sees to core, and
      # branches on the status core returns. It never decides money itself.
      #
      #   PENDING -> create + confirm --> CAPTURED | DECLINED | FAILED   (done)
      #                               --> REQUIRES_ACTION  (3DS: wait for the buyer, else cancel)
      #                               --> AUTHORIZED       (wait for capture or cancel, else cancel)
      #                               --> UNKNOWN          (timeout: replay create, then search)
      #
      # Signals: stripe_event {stripe_event_id, type}, capture {amount_minor (optional, partial)},
      # cancel {reason}.
      # Query: state.
      class Payment < Temporalio::Workflow::Definition
        workflow_name "PaymentWorkflow"
        workflow_query_attr_reader :state

        TERMINAL = %w[CAPTURED DECLINED CANCELED FAILED].freeze

        # How long a buyer has to finish 3D Secure before the attempt is canceled.
        ACTION_WINDOW = 24 * 3600
        # Card authorizations last about 7 days; release ours before Stripe does.
        AUTH_WINDOW = 6 * 24 * 3600
        # Stripe keeps idempotency keys for at least 24 hours. Inside this window
        # replaying the create is safe; after it, only a metadata search is.
        KEY_WINDOW = 23 * 3600
        # After this an unknown outcome is left to reconciliation.
        UNKNOWN_GIVE_UP = 3 * 24 * 3600
        # While waiting, re-read Stripe this often in case a webhook was lost.
        ACTION_POLL = 15 * 60
        AUTH_POLL = 6 * 3600

        STRIPE_RETRY = Temporalio::RetryPolicy.new(
          initial_interval: 1, backoff_coefficient: 2.0, max_interval: 60,
          non_retryable_error_types: %w[StripeCardError StripeInvalidRequest StripeIdempotencyMismatch
                                        StripeAuthentication StripePermission]
        )
        CORE_RETRY = Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)

        def initialize
          super
          @state = { "status" => "PENDING", "payment_intent_id" => nil }
          @events_seen = 0
          @capture_requested = false
          @capture_amount = nil
          @cancel_reason = nil
        end

        workflow_signal
        def stripe_event(_event = nil)
          @events_seen += 1
        end

        workflow_signal
        def capture(input = nil)
          @capture_requested = true
          @capture_amount = input["amount_minor"] if input.is_a?(Hash)
        end

        workflow_signal
        def cancel(input = nil)
          @cancel_reason = input.is_a?(Hash) && input["reason"] ? input["reason"] : "requested_by_customer"
        end

        def execute(input)
          @input = input
          @attempt_id = input.fetch("attempt_id")
          @started_at = Temporalio::Workflow.now
          @state["attempt_id"] = @attempt_id

          create_payment_intent
          until TERMINAL.include?(status) || @state["gave_up"]
            case status
            when "REQUIRES_ACTION" then await_customer_action
            when "AUTHORIZED" then await_capture_decision
            when "CAPTURE_REQUESTED" then capture_payment_intent
            # Core took the merchant's void before its signal reached us.
            when "CANCEL_REQUESTED" then cancel_payment_intent(@cancel_reason || "requested_by_customer")
            when "PENDING", "UNKNOWN" then resolve_unknown
            else raise Temporalio::Error::ApplicationError.new("unexpected attempt status #{status}", non_retryable: true)
            end
          end
          @state
        end

        private

        def status = @state["status"]

        def payment_intent_id = @state["payment_intent_id"]

        # -- states ------------------------------------------------------------

        def create_payment_intent
          apply(stripe("StripeCreatePaymentIntent", create_input), "api")
        rescue Temporalio::Error::ActivityError => e
          handle_create_failure(e)
        end

        def handle_create_failure(error)
          case failure_type(error)
          when "StripeInvalidRequest", "StripeCardError"
            # Stripe refused before creating a PaymentIntent (for example a
            # detached payment method). Nothing was charged.
            record(core("CoreFailCardPayment", "attempt_id" => @attempt_id, "code" => failure_type(error),
                                               "message" => error.cause&.message.to_s))
          when "StripeIdempotencyMismatch", "StripeAuthentication", "StripePermission"
            # A bug or a configuration problem, not a payment outcome: record it
            # and fail loudly so it is seen.
            mark_unknown(failure_type(error))
            raise error
          else
            # Timed out or kept failing transiently: Stripe may or may not have
            # created the PaymentIntent. Never guess.
            mark_unknown("create: #{failure_type(error) || error.cause.class.name.split('::').last}")
          end
        end

        def await_customer_action
          deadline = @started_at + ACTION_WINDOW
          wait_for(deadline, ACTION_POLL) { @cancel_reason }
          return cancel_payment_intent(@cancel_reason || "abandoned") if @cancel_reason || past?(deadline)

          refresh
        end

        def await_capture_decision
          deadline = @started_at + AUTH_WINDOW
          wait_for(deadline, AUTH_POLL) { @capture_requested || @cancel_reason }
          return capture_payment_intent if @capture_requested
          return cancel_payment_intent(@cancel_reason || "abandoned") if @cancel_reason || past?(deadline)

          refresh
        end

        def capture_payment_intent
          input = { "attempt_id" => @attempt_id, "payment_intent_id" => payment_intent_id }
          input["amount_minor"] = @capture_amount if @capture_amount
          apply(stripe("StripeCapturePaymentIntent", input), "api")
        rescue Temporalio::Error::ActivityError => e
          raise unless failure_type(e) == "StripeInvalidRequest"

          # Already captured or canceled at Stripe: take Stripe's word for it.
          refresh
        end

        def cancel_payment_intent(reason)
          input = { "attempt_id" => @attempt_id, "payment_intent_id" => payment_intent_id, "reason" => reason }
          apply(stripe("StripeCancelPaymentIntent", input), "api")
        rescue Temporalio::Error::ActivityError => e
          raise unless failure_type(e) == "StripeInvalidRequest"

          # It succeeded or was canceled meanwhile; whatever Stripe says wins.
          refresh
        end

        # The outcome of the create is unknown. Inside the idempotency-key window
        # replaying the create returns the original answer (or creates the one
        # and only PaymentIntent). Later, find it by metadata. Back off between
        # tries, and after UNKNOWN_GIVE_UP leave it to reconciliation.
        def resolve_unknown
          delay = 30
          loop do
            pi = lookup_payment_intent
            return apply(pi, "lookup") if pi

            if elapsed > UNKNOWN_GIVE_UP
              @state["gave_up"] = true
              return
            end
            Temporalio::Workflow.sleep(delay)
            delay = [delay * 2, 3600].min
          end
        end

        def lookup_payment_intent
          return stripe("StripeRetrievePaymentIntent", "payment_intent_id" => payment_intent_id) if payment_intent_id
          return stripe("StripeCreatePaymentIntent", create_input) if elapsed < KEY_WINDOW

          stripe("StripeFindPaymentIntent", "attempt_id" => @attempt_id)
        rescue Temporalio::Error::ActivityError => e
          # Still unreachable, or the replayed create was refused outright.
          raise if %w[StripeIdempotencyMismatch StripeAuthentication StripePermission].include?(failure_type(e))

          nil
        end

        # Re-reads the PaymentIntent and lets core apply it. Used after a
        # webhook signal, a poll, or a refused capture or cancel.
        def refresh
          apply(stripe("StripeRetrievePaymentIntent", "payment_intent_id" => payment_intent_id), "lookup")
        end

        # -- helpers -----------------------------------------------------------

        # Waits until the block is true, a Stripe event arrives, `poll` seconds
        # pass, or the deadline passes, whichever is first.
        def wait_for(deadline, poll)
          seen = @events_seen
          timeout = (deadline - Temporalio::Workflow.now).clamp(1, poll)
          Temporalio::Workflow.timeout(timeout) do
            Temporalio::Workflow.wait_condition { @events_seen > seen || yield }
          end
        rescue Timeout::Error
          nil
        end

        def past?(deadline) = Temporalio::Workflow.now >= deadline

        def elapsed = Temporalio::Workflow.now - @started_at

        def apply(payment_intent, source)
          @state["payment_intent_id"] ||= payment_intent["id"]
          record(core("CoreApplyPaymentIntent",
                      "attempt_id" => @attempt_id, "payment_intent" => payment_intent, "source" => source))
        end

        def mark_unknown(reason)
          record(core("CoreMarkOutcomeUnknown", "attempt_id" => @attempt_id, "reason" => reason))
        end

        def record(attempt)
          @state["status"] = attempt.fetch("status")
          @state["payment_intent_id"] = attempt["payment_intent_id"] || @state["payment_intent_id"]
          attempt
        end

        def create_input
          @input.slice("attempt_id", "order_id", "kind", "amount_minor", "currency", "capture_method",
                       "stripe_payment_method_id", "stripe_customer_id")
        end

        def stripe(activity, input)
          Temporalio::Workflow.execute_activity(
            activity, input,
            task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30, schedule_to_close_timeout: 600,
            retry_policy: STRIPE_RETRY
          )
        end

        def core(activity, input)
          Temporalio::Workflow.execute_activity(activity, input, start_to_close_timeout: 30, retry_policy: CORE_RETRY)
        end

        # The ApplicationError type behind an activity failure, if any (nil for
        # a timeout).
        def failure_type(error)
          error.cause.is_a?(Temporalio::Error::ApplicationError) ? error.cause.type : nil
        end
      end
    end
  end
end
