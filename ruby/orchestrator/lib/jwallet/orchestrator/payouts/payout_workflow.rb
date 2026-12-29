# frozen_string_literal: true

require "timeout"
require "temporalio/retry_policy"
require "temporalio/workflow"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Payouts
      # Pays out one merchant's available balance in one currency.
      #
      #   1. core moves the available balance into a payout (idempotent on this
      #      workflow's id, so a retried start never creates a second payout)
      #   2. Stripe Transfer to the connected account, then core records it
      #   3. Stripe Payout from the connected account, then core records it
      #   4. wait for evidence: a payout.paid or payout.failed webhook
      #      (signal stripe_event), or Stripe's own answer when we read the
      #      payout on a timer. A timer never decides the outcome by itself.
      #   5. paid: core settles. failed (before or after paid): core marks it
      #      failed, Stripe reverses the Transfer, core releases the money to
      #      the merchant's available balance for the next payout.
      #
      # Stripe calls carry idempotency keys derived from the payout id and look
      # up our reference before creating, so a retry never sends a second
      # transfer or payout. A Stripe call's unknown outcome is retried with
      # the same key; only Stripe's definite refusal (a non-retryable error)
      # releases money.
      class PayoutWorkflow < Temporalio::Workflow::Definition
        workflow_name "PayoutWorkflow"

        # How often to read the payout from Stripe while waiting for a webhook.
        POLL_INTERVAL = 6 * 60 * 60
        # How long after paid to keep listening for a late payout.failed.
        LATE_FAILURE_WINDOW = 10 * 24 * 60 * 60
        # Card money reaches the platform's Stripe balance days after the sale.
        # Until enough has arrived, ask again this often, for this long.
        FUNDS_RETRY_INTERVAL = 60 * 60
        FUNDS_WAIT = 7 * 24 * 60 * 60
        STRIPE_REJECTIONS = %w[StripeInvalidRequest StripePermission StripeAuthentication StripeIdempotencyMismatch
                               StripeCardError].freeze

        CORE_OPTIONS = {
          start_to_close_timeout: 30,
          retry_policy: Temporalio::RetryPolicy.new(initial_interval: 1, max_interval: 60,
                                                    non_retryable_error_types: ["CoreRejected"])
        }.freeze
        STRIPE_OPTIONS = {
          task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 60,
          retry_policy: Temporalio::RetryPolicy.new(initial_interval: 2, max_interval: 300,
                                                    non_retryable_error_types: STRIPE_REJECTIONS)
        }.freeze

        def self.workflow_id(merchant_id, currency, date) = "payout-#{merchant_id}-#{currency}-#{date}"

        def initialize
          super
          @status = "STARTED"
          @payout = nil
          @evidence = {}
        end

        # Stripe evidence routed by metadata.jwallet_workflow_id:
        # {stripe_event_id, type, object_id, account, object}.
        workflow_signal
        def stripe_event(event)
          object = event.fetch("object", {}) || {}
          case event["type"]
          when "payout.paid" then @evidence[event["object_id"]] ||= { "status" => "paid" }
          when "payout.failed" then @evidence[event["object_id"]] =
                                      { "status" => "failed", "failure_code" => object["failure_code"] || "unknown" }
          end
        end

        workflow_query
        def state = { "status" => @status, "payout" => @payout }

        # input: merchant_id, currency, minimum_minor (default 1), and optionally
        # poll_interval, late_failure_window and funds_wait in seconds.
        def execute(input)
          @poll_interval = input.fetch("poll_interval", POLL_INTERVAL)
          @late_failure_window = input.fetch("late_failure_window", LATE_FAILURE_WINDOW)
          @funds_wait = input.fetch("funds_wait", FUNDS_WAIT)
          created = core("CoreCreatePayout", "key" => Temporalio::Workflow.info.workflow_id,
                                             "merchant_id" => input.fetch("merchant_id"), "currency" => input.fetch("currency"),
                                             "minimum_minor" => input.fetch("minimum_minor", 1))
          return finish("SKIPPED", "reason" => created["skipped_reason"]) unless created["payout_id"]

          @payout = created
          transfer = send_transfer
          return release_rejected(transfer) if transfer[:rejected]

          @payout = core("CoreRecordPayoutTransfer", "payout_id" => payout_id, "stripe_transfer_id" => transfer.fetch("id"))
          pay_out
        end

        private

        def pay_out
          sent = stripe_or_rejection("StripeCreatePayout", stripe_input)
          return fail_and_release(sent[:rejected]) if sent[:rejected]

          @payout = core("CoreRecordPayoutSent", "payout_id" => payout_id, "stripe_payout_id" => sent.fetch("id"))
          note_status(sent)
          outcome = await_outcome
          return fail_and_release(outcome["failure_code"]) if outcome["status"] == "failed"

          @payout = core("CoreMarkPayoutPaid", "payout_id" => payout_id, "stripe_payout_id" => stripe_payout_id)
          @status = "PAID"
          late = watch_for_late_failure
          late ? fail_and_release(late["failure_code"]) : finish("PAID")
        end

        # The merchant's money is owed whether or not Stripe has settled the
        # sales behind it, so a platform balance that is short is a reason to
        # wait (the payout stays PENDING), not to fail the payout. Each ask
        # has its own number, because Stripe replays a refusal to the same
        # idempotency key. A refusal means nothing moved, and the activity
        # looks for an existing transfer first, so asking again is safe.
        def send_transfer
          deadline = Temporalio::Workflow.now + @funds_wait
          (1..).each do |ask|
            input = ask > 1 ? stripe_input.merge("ask" => ask) : stripe_input
            transfer = stripe_or_rejection("StripeCreateTransfer", input)
            waiting = transfer[:rejected] && transfer[:code] == "balance_insufficient" &&
                      Temporalio::Workflow.now < deadline && Temporalio::Workflow.patched("wait-for-platform-funds")
            return transfer unless waiting

            @status = "AWAITING_FUNDS"
            Temporalio::Workflow.sleep(FUNDS_RETRY_INTERVAL)
          end
        end

        def await_outcome
          @status = "AWAITING_STRIPE"
          loop do
            Temporalio::Workflow.timeout(@poll_interval) { Temporalio::Workflow.wait_condition { @evidence[stripe_payout_id] } }
            return @evidence[stripe_payout_id]
          rescue Timeout::Error
            note_status(stripe("StripeRetrievePayout", stripe_input.merge("stripe_payout_id" => stripe_payout_id)))
            return @evidence[stripe_payout_id] if @evidence[stripe_payout_id]
          end
        end

        # A paid payout can still fail later (the bank returns it). Keep
        # listening for a while; the window only ends the listening.
        def watch_for_late_failure
          Temporalio::Workflow.timeout(@late_failure_window) do
            Temporalio::Workflow.wait_condition { @evidence.dig(stripe_payout_id, "status") == "failed" }
          end
          @evidence[stripe_payout_id]
        rescue Timeout::Error
          nil
        end

        # Stripe refused the transfer, so no money moved: record Stripe's
        # reason on the payout, then put the money back.
        def release_rejected(transfer)
          if Temporalio::Workflow.patched("record-transfer-rejection")
            @payout = core("CoreMarkPayoutFailed", "payout_id" => payout_id, "failure_code" => transfer[:code])
          end
          finish(core("CoreReleasePayout", "payout_id" => payout_id)["status"], "reason" => transfer[:rejected],
                                                                                "failure_code" => transfer[:code])
        end

        def fail_and_release(failure_code)
          @payout = core("CoreMarkPayoutFailed", "payout_id" => payout_id, "failure_code" => failure_code.to_s)
          reversal = stripe("StripeCreateTransferReversal",
                            stripe_input.merge("stripe_transfer_id" => @payout.fetch("stripe_transfer_id")))
          @payout = core("CoreReleasePayout", "payout_id" => payout_id, "stripe_reversal_id" => reversal.fetch("id"))
          finish("RELEASED", "failure_code" => failure_code)
        end

        # A payout object Stripe returned is evidence in itself.
        def note_status(payout_object)
          case payout_object["status"]
          when "paid" then @evidence[payout_object["id"]] ||= { "status" => "paid" }
          when "failed" then @evidence[payout_object["id"]] =
                               { "status" => "failed", "failure_code" => payout_object["failure_code"] || "unknown" }
          end
        end

        def stripe_input
          {
            "payout_id" => payout_id, "workflow_id" => Temporalio::Workflow.info.workflow_id,
            "amount_minor" => @payout.fetch("amount_minor"),
            "currency" => @payout.fetch("currency"), "stripe_account_id" => @payout.fetch("stripe_account_id")
          }
        end

        def payout_id = @payout.fetch("payout_id")

        def stripe_payout_id = @payout["stripe_payout_id"].to_s

        def finish(status, extra = {})
          @status = status
          { "status" => status, "payout_id" => @payout&.fetch("payout_id") }.merge(extra)
        end

        def core(activity, input) = Temporalio::Workflow.execute_activity(activity, input, **CORE_OPTIONS)

        def stripe(activity, input) = Temporalio::Workflow.execute_activity(activity, input, **STRIPE_OPTIONS)

        # Stripe's error code ("balance_insufficient"), or the error type
        # when Stripe gave none.
        def rejection_code(cause)
          details = cause.details.first
          code = details.is_a?(Hash) ? details["code"] : nil
          code.to_s.empty? ? cause.type.gsub(/(?<!^)([A-Z])/, '_\\1').downcase : code
        end

        # Returns the activity's result, or {rejected: type, code:} when Stripe
        # definitely refused, so nothing was created.
        def stripe_or_rejection(activity, input)
          stripe(activity, input)
        rescue Temporalio::Error::ActivityError => e
          cause = e.cause
          raise unless cause.is_a?(Temporalio::Error::ApplicationError) && STRIPE_REJECTIONS.include?(cause.type)

          { rejected: cause.type, code: rejection_code(cause) }
        end
      end
    end
  end
end
