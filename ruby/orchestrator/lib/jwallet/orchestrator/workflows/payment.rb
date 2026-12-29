# frozen_string_literal: true

require "json"
require "time"
require "temporalio/retry_policy"
require "timeout"
require "temporalio/workflow"
require_relative "../../orchestrator"
require_relative "../activities/core_payments"
require_relative "payment/stripe_calls"

module Jwallet
  module Orchestrator
    module Workflows
      # Drives one card or bank payment attempt through Stripe.
      #
      # Core commits the attempt (a durable id) before this starts, with id
      # "card-payment-<attempt_id>". The workflow calls Stripe through the
      # bridge's activities, hands every PaymentIntent it sees to core, and
      # branches on the status core returns. It never decides money itself.
      #
      #   PENDING -> create + confirm --> CAPTURED | FAILED              (done)
      #                               --> DECLINED         (cancel, so it cannot be paid later; done)
      #                               --> REQUIRES_ACTION  (3DS: wait for the buyer, else cancel)
      #                               --> AUTHORIZED       (wait for capture or cancel, else cancel)
      #                               --> PROCESSING       (a bank payment: wait days for the bank)
      #                               --> UNKNOWN          (timeout: replay create, then search)
      #
      # It can be started at any time for an attempt that has not ended, also
      # when an earlier run was lost: it reads the PaymentIntent if one is
      # known, replays the create while Stripe still remembers its idempotency
      # key, and only searches after that. It ends when the attempt has ended,
      # and never gives up before; an outage only makes it wait longer.
      #
      # Input: attempt_id, order_id, kind, amount_minor, currency,
      # capture_method, stripe_payment_method_id, stripe_customer_id,
      # payment_type (Stripe's, card if absent), recurring (SETUP or RENEWAL,
      # for a subscription's payments), created_at (when core committed the attempt, RFC 3339), and
      # payment_intent_id if core knows it.
      # Signals: stripe_event {stripe_event_id, type}, capture {amount_minor (optional, partial)},
      # cancel {reason}.
      # Query: state.
      class Payment < Temporalio::Workflow::Definition
        include StripeCalls

        workflow_name "PaymentWorkflow"
        workflow_query_attr_reader :state

        TERMINAL = %w[CAPTURED DECLINED CANCELED FAILED].freeze
        # Nothing is known yet: only Stripe's next answer moves these on.
        UNRESOLVED = %w[PENDING UNKNOWN].freeze

        # How long a buyer has to finish 3D Secure before the attempt is canceled.
        ACTION_WINDOW = 24 * 3600
        # Card authorizations last about 7 days; release ours before Stripe does.
        AUTH_WINDOW = 6 * 24 * 3600
        # Stripe keeps idempotency keys for at least 24 hours. Inside this window
        # replaying the create is safe; after it, only a metadata search is.
        KEY_WINDOW = 23 * 3600
        # When this long after the window Stripe's search still finds nothing,
        # the create never reached Stripe. The attempt fails: a buyer is not
        # charged a day after they gave up.
        NEVER_SENT_AFTER = KEY_WINDOW + (2 * 3600)
        # Waits between tries when nothing has changed.
        FIRST_PAUSE = 30
        MAX_PAUSE = 3600
        # While waiting, re-read Stripe this often in case a webhook was lost.
        ACTION_POLL = 15 * 60
        AUTH_POLL = 6 * 3600
        # Banks answer after days; Stripe tells us the moment they do.
        BANK_POLL = 6 * 3600

        STRIPE_REFUSALS = %w[StripeCardError StripeInvalidRequest StripeIdempotencyMismatch
                             StripeAuthentication StripePermission].freeze
        # Bugs or configuration problems, not payment outcomes: the run fails so
        # it is seen, and the recovery sweep starts another one.
        MISCONFIGURED = %w[StripeIdempotencyMismatch StripeAuthentication StripePermission].freeze
        STRIPE_RETRY = Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 60,
                                                   non_retryable_error_types: STRIPE_REFUSALS)
        # How long the create is retried before the attempt is marked UNKNOWN.
        CREATE_PATIENCE = 600
        CORE_RETRY = Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)

        def initialize
          super
          @state = { "status" => "PENDING", "payment_intent_id" => nil }
          @events_seen = 0
          @events_read = 0
          @pause = FIRST_PAUSE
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
          @state["attempt_id"] = @attempt_id
          # Runs started before inputs carried created_at replay their old
          # steps (no wait after an unchanged answer); see the uses of @resumes.
          @resumes = input.key?("created_at") || Temporalio::Workflow.patched("payment-resume")
          @started_at = Temporalio::Workflow.now

          start
          until TERMINAL.include?(status)
            case status
            when "REQUIRES_ACTION" then await_customer_action
            when "AUTHORIZED" then await_capture_decision
            when "PROCESSING" then await_bank
            when "CAPTURE_REQUESTED" then capture_payment_intent
            # Core took the merchant's void before its signal reached us.
            when "CANCEL_REQUESTED" then cancel_payment_intent(@cancel_reason || "requested_by_customer")
            when *UNRESOLVED then resolve_unknown
            else raise Temporalio::Error::ApplicationError.new("unexpected attempt status #{status}", non_retryable: true)
            end
          end
          @state
        end

        private

        # The first step: create the PaymentIntent, unless this attempt may
        # already have one.
        def start
          return create_payment_intent unless @resumes

          read_attempt unless @input["created_at"]
          return if TERMINAL.include?(status)

          @started_at = Time.iso8601(@input["created_at"]) if @input["created_at"]
          @state["payment_intent_id"] ||= @input["payment_intent_id"]
          return create_payment_intent if payment_intent_id.nil? && elapsed < KEY_WINDOW

          resolve_unknown
        end

        # For a caller that did not say how old the attempt is.
        def read_attempt
          attempt = record(core("CoreGetCardPayment", "attempt_id" => @attempt_id))
          @input = @input.merge("created_at" => attempt["created_at"]).compact
        end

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
            fail_attempt(failure_type(error), error.cause&.message.to_s)
          when *MISCONFIGURED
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

        # There is no deadline: the money is with the bank, and only the bank
        # can say what became of it.
        def await_bank
          wait_for(Temporalio::Workflow.now + BANK_POLL, BANK_POLL) { false }
          refresh
        end

        def capture_payment_intent
          change("StripeCapturePaymentIntent", { "amount_minor" => @capture_amount }.compact)
        end

        def cancel_payment_intent(reason)
          change("StripeCancelPaymentIntent", { "reason" => reason })
        end

        # Captures or cancels. If Stripe refuses, the PaymentIntent was captured
        # or canceled meanwhile: take Stripe's word for it.
        def change(activity, extra)
          before = status
          input = { "attempt_id" => @attempt_id, "payment_intent_id" => payment_intent_id, **extra }
          apply(stripe(activity, input), "api")
        rescue Temporalio::Error::ActivityError => e
          raise unless failure_type(e) == "StripeInvalidRequest"

          refresh
          pause if @resumes && status == before
        end

        # The outcome of the create is unknown, or Stripe is still processing.
        # Asks again until the answer moves the attempt on.
        def resolve_unknown
          loop do
            @events_read = @events_seen
            answer = look_up
            apply(answer, "lookup") if answer.is_a?(Hash)
            return fail_never_sent if @resumes && answer == :none && elapsed > NEVER_SENT_AFTER
            return unless UNRESOLVED.include?(status) && (@resumes || !answer.is_a?(Hash))

            pause
          end
        end

        # The attempt's PaymentIntent, :none if Stripe says there is none, or
        # nil when there is no telling yet. Inside the idempotency-key window
        # replaying the create returns the original answer (or creates the one
        # and only PaymentIntent); later, only a search by metadata is safe.
        def look_up
          return stripe("StripeRetrievePaymentIntent", "payment_intent_id" => payment_intent_id) if payment_intent_id
          return stripe("StripeCreatePaymentIntent", create_input) if elapsed < KEY_WINDOW

          stripe("StripeFindPaymentIntent", "attempt_id" => @attempt_id) || :none
        rescue Temporalio::Error::ActivityError => e
          raise if MISCONFIGURED.include?(failure_type(e))

          if @resumes && payment_intent_id.nil? && %w[StripeInvalidRequest StripeCardError].include?(failure_type(e))
            handle_create_failure(e)
          end
          nil
        end

        def fail_never_sent = fail_attempt("not_sent", "The payment never reached Stripe.")

        # Re-reads the PaymentIntent and lets core apply it. Used after a
        # webhook signal, a poll, or a refused capture or cancel.
        def refresh
          @events_read = @events_seen
          apply(stripe("StripeRetrievePaymentIntent", "payment_intent_id" => payment_intent_id), "lookup")
        rescue Temporalio::Error::ActivityError => e
          raise unless @resumes && failure_type(e) == "StripeInvalidRequest"

          # Stripe does not know this PaymentIntent. That needs a person, but it
          # is no reason to stop watching.
          @state["last_error"] = e.cause.message
        end

        # -- helpers -----------------------------------------------------------

        # Waits until the block is true, a Stripe event arrives, `poll` seconds
        # pass, or the deadline passes, whichever is first. An event that came
        # in after the last read of Stripe began counts as news.
        def wait_for(deadline, poll)
          seen = @resumes ? @events_read : @events_seen
          timeout = (deadline - Temporalio::Workflow.now).clamp(1, poll)
          Temporalio::Workflow.timeout(timeout) do
            Temporalio::Workflow.wait_condition { @events_seen > seen || yield }
          end
        rescue Timeout::Error
          nil
        end

        # Nothing has changed: wait, longer each time, or until an event says
        # something did.
        def pause
          delay = @pause
          @pause = [@pause * 2, MAX_PAUSE].min
          return Temporalio::Workflow.sleep(delay) unless @resumes

          wait_for(Temporalio::Workflow.now + delay, delay) { false }
        end

        def past?(deadline) = Temporalio::Workflow.now >= deadline

        def elapsed = Temporalio::Workflow.now - @started_at

        def apply(payment_intent, source)
          @state["payment_intent_id"] ||= payment_intent["id"]
          if declined?(payment_intent) && Temporalio::Workflow.patched("cancel-declined")
            payment_intent = close_declined(payment_intent)
          end
          record(core("CoreApplyPaymentIntent",
                      "attempt_id" => @attempt_id, "payment_intent" => payment_intent, "source" => source))
        end

        def fail_attempt(code, message)
          record(core("CoreFailCardPayment", "attempt_id" => @attempt_id, "code" => code, "message" => message))
        end

        def mark_unknown(reason) = record(core("CoreMarkOutcomeUnknown", "attempt_id" => @attempt_id, "reason" => reason))

        def record(attempt)
          @pause = FIRST_PAUSE if @state["status"] != attempt.fetch("status")
          @state["status"] = attempt.fetch("status")
          @state["payment_intent_id"] = attempt["payment_intent_id"] || @state["payment_intent_id"]
          attempt
        end

        def create_input
          @input.slice("attempt_id", "order_id", "kind", "amount_minor", "currency", "capture_method",
                       "stripe_payment_method_id", "stripe_customer_id", "payment_type", "recurring")
        end

        def core(activity, input)
          Temporalio::Workflow.execute_activity(activity, input, start_to_close_timeout: 30, retry_policy: CORE_RETRY)
        end
      end
    end
  end
end
