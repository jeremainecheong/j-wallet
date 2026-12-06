# frozen_string_literal: true

require "temporalio/activity"
require "temporalio/client"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Activities
      # Recovers card payment attempts whose PaymentWorkflow start or signal
      # was lost after core committed them (edge_api starts the workflow after
      # StartCardPayment, and signals it after RequestCapture or
      # VoidCardAuthorization; either can fail once core has committed).
      #
      # Top-ups and the card leg of a funding plan (split or card-only) are
      # started the same way from core's StartTopup / ExecuteFundingPlan, so
      # they are swept too, with the workflow kind core hands edge_api.
      #
      # For each attempt that has sat in a state needing a workflow for more
      # than min_age_seconds:
      # - PENDING, UNKNOWN: start PaymentWorkflow with the attempt's id.
      # - CAPTURE_REQUESTED, CANCEL_REQUESTED: send capture or cancel with
      #   signal-with-start.
      # A running workflow makes the start a no-op and the signal harmless (it
      # only sets a flag), and only a failed workflow is ever started again.
      # It never calls StartCardPayment or creates an attempt, so a lost start
      # can never become a second charge.
      class SweepCardPayments < Temporalio::Activity::Definition
        activity_name "SweepCardPayments"

        ATTEMPTS = Sequel[:payments][:payment_attempts]
        WORKFLOW = "PaymentWorkflow"
        SIGNALS = { "CAPTURE_REQUESTED" => ["capture", {}],
                    "CANCEL_REQUESTED" => ["cancel", { "reason" => "requested_by_customer" }] }.freeze
        STALE = %w[PENDING UNKNOWN] + SIGNALS.keys
        KINDS = %w[ORDER TOPUP].freeze
        # Authorizations expire after about 7 days; older attempts are left to
        # reconciliation.
        MAX_AGE = 7 * 24 * 3600
        LIMIT = 500
        REUSE = Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY

        def initialize(db: nil, client: nil)
          super()
          @db = db
          @client = client
        end

        # input: min_age_seconds. Returns counts for the sweep's result.
        def execute(input = {})
          counts = { "found" => 0, "started" => 0, "signaled" => 0 }
          stale((input || {}).fetch("min_age_seconds", 300)).each do |row|
            counts["found"] += 1
            outcome = recover(row)
            counts[outcome] += 1 if outcome
          end
          counts
        end

        def stale(min_age)
          idle_since = Sequel.lit("now() - ?::INTERVAL", "#{Integer(min_age)} seconds")
          oldest = Sequel.lit("now() - ?::INTERVAL", "#{MAX_AGE} seconds")
          db[ATTEMPTS].where(kind: KINDS, status: STALE)
                      .where(Sequel[:updated_at] < idle_since).where(Sequel[:created_at] > oldest)
                      .order(:updated_at).limit(LIMIT).all
        end

        private

        def recover(row)
          id = "card-payment-#{row[:id]}"
          signal = SIGNALS[row[:status]]
          if signal
            start = Temporalio::Client::WithStartWorkflowOperation.new(WORKFLOW, input(row), id:, task_queue: TASK_QUEUE,
                                                                                             id_reuse_policy: REUSE)
            client.signal_with_start_workflow(signal[0], signal[1], start_workflow_operation: start)
            "signaled"
          else
            client.start_workflow(WORKFLOW, input(row), id:, task_queue: TASK_QUEUE, id_reuse_policy: REUSE)
            "started"
          end
        rescue Temporalio::Error::WorkflowAlreadyStartedError
          nil
        end

        # The same input edge_api's PaymentWorkflows.start sends.
        def input(row)
          input = { "attempt_id" => row[:id], "order_id" => row[:order_id], "amount_minor" => row[:amount],
                    "currency" => row[:currency], "capture_method" => row[:capture_method],
                    "stripe_payment_method_id" => row[:stripe_payment_method_id],
                    "stripe_customer_id" => row[:stripe_customer_id] }
          kind = workflow_kind(row)
          input["kind"] = kind if kind
          input
        end

        # Core's CardAttemptToRun kind: "topup" for top-ups, "capture" for a
        # funding plan's card leg, none for a plain order payment.
        def workflow_kind(row)
          if row[:kind] == "TOPUP" then "topup"
          elsif row[:funding_plan_id] then "capture"
          end
        end

        def db = @db || Orchestrator.db
        def client = @client || Temporalio::Activity::Context.current.client
      end
    end
  end
end
