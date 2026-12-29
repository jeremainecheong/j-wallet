# frozen_string_literal: true

require "grpc"
require "json"
require "jwallet_proto"
require "temporalio/activity"
require "temporalio/error"
require "temporalio/workflow"
require_relative "../orchestrator"

module Jwallet
  module Orchestrator
    # What J-Wallet's own merchants pay it, through Stripe Billing. Core
    # decides what a plan change means and what a subscription entitles to;
    # these workflows make the Stripe calls in between and tell core the
    # result. Money and plans change in core only from what Stripe reports.
    module Billing
      V1 = Jwallet::Core::V1

      CORE = { start_to_close_timeout: 15, retry_policy: Temporalio::RetryPolicy.new(max_interval: 30) }.freeze
      # Someone is waiting on the page: give up after a minute, they can retry.
      WAITING = { task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 20, schedule_to_close_timeout: 60,
                  retry_policy: Temporalio::RetryPolicy.new(max_interval: 10) }.freeze
      BACKGROUND = { task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30,
                     retry_policy: Temporalio::RetryPolicy.new(max_interval: 600) }.freeze

      # Business errors from core will not fix themselves.
      NON_RETRYABLE = [GRPC::InvalidArgument, GRPC::NotFound, GRPC::FailedPrecondition].freeze
      ENDED = %w[canceled incomplete_expired].freeze

      class << self
        attr_writer :stub

        def stub
          @stub ||= Jwallet::CoreStub.build(V1::BillingService, ENV.fetch("CORE_GRPC_ADDRESS", "localhost:50051"),
                                            caller: "orchestrator")
        end

        def call(method, request)
          stub.public_send(method, request)
        rescue *NON_RETRYABLE => e
          raise Temporalio::Error::ApplicationError.new(e.details, type: "Core#{e.class.name.split('::').last}",
                                                                   non_retryable: true)
        end

        # Every field, also those at their default, with "" as nil.
        def fields(message, *names) = names.to_h { [it, message[it].then { |value| value unless value == "" }] }
      end

      # Input: {account_id, plan_code}. Returns the PlanChange message.
      class CoreGetPlanChange < Temporalio::Activity::Definition
        PLAN = %w[code version name monthly_price currency lookup_key].freeze

        def execute(input)
          change = Billing.call(:get_plan_change, V1::GetPlanChangeRequest.new(**input.slice("account_id", "plan_code")))
          Billing.fields(change, "kind", "account_id", "has_pending_change", "stripe_customer_id", "stripe_subscription_id",
                         "checkout_session_id", "name", "email")
                 .merge("plan" => plan(change.plan), "current_plan" => plan(change.current_plan))
        end

        private

        def plan(plan) = Billing.fields(plan, *PLAN)
      end

      # Input: account_id. Returns the account's Stripe ids, nil where unset.
      class CoreGetBillingRefs < Temporalio::Activity::Definition
        def execute(account_id)
          Billing.fields(Billing.call(:get_billing_refs, V1::GetBillingRefsRequest.new(account_id:)),
                         "account_id", "stripe_customer_id", "stripe_subscription_id", "checkout_session_id")
        end
      end

      # Input: {account_id, stripe_customer_id}.
      class CoreRecordBillingCustomer < Temporalio::Activity::Definition
        def execute(input)
          Billing.call(:record_billing_customer, V1::RecordBillingCustomerRequest.new(**input)).stripe_customer_id
        end
      end

      # Input: {account_id, checkout_session_id}.
      class CoreRecordCheckoutSession < Temporalio::Activity::Definition
        def execute(input)
          Billing.call(:record_checkout_session, V1::RecordCheckoutSessionRequest.new(**input)).checkout_session_id
        end
      end

      # Input: {snapshot, observed_at} as StripeRetrieveSubscription returns
      # them. Returns the account's state; account_id is nil when the
      # subscription is not one of ours.
      class CoreApplySubscriptionSnapshot < Temporalio::Activity::Definition
        def execute(input)
          request = V1::ApplySubscriptionSnapshotRequest.new(snapshot_json: JSON.generate(input.fetch("snapshot")),
                                                             observed_at: input.fetch("observed_at"))
          Billing.fields(Billing.call(:apply_subscription_snapshot, request),
                         "account_id", "plan", "subscription_status", "has_usage_to_bill")
        end
      end

      # Input: {snapshot, observed_at} as StripeRetrieveInvoice returns them.
      class CoreApplyInvoiceSnapshot < Temporalio::Activity::Definition
        def execute(input)
          request = V1::ApplyInvoiceSnapshotRequest.new(snapshot_json: JSON.generate(input.fetch("snapshot")),
                                                        observed_at: input.fetch("observed_at"))
          Billing.call(:apply_invoice_snapshot, request).account_id
        end
      end

      # Input: account_id. Returns the overage still to bill, one entry per
      # finished period.
      class CoreListUsageCharges < Temporalio::Activity::Definition
        def execute(account_id)
          Billing.call(:list_usage_charges, V1::ListUsageChargesRequest.new(account_id:)).charges.map do |charge|
            Billing.fields(charge, "period_id", "stripe_customer_id", "amount", "currency", "description")
          end
        end
      end

      # Input: {period_id, stripe_invoice_item_id}.
      class CoreRecordUsageCharge < Temporalio::Activity::Definition
        def execute(input)
          Billing.call(:record_usage_charge, V1::RecordUsageChargeRequest.new(**input))
          nil
        end
      end

      # Returns the ids of accounts to read from Stripe again.
      class CoreListAccountsToSync < Temporalio::Activity::Definition
        def execute = Billing.call(:list_accounts_to_sync, V1::ListAccountsToSyncRequest.new).account_ids.to_a
      end

      # Counts finished days of usage until none are left, for up to 50,000
      # merchants a run.
      class CoreRollUpUsage < Temporalio::Activity::Definition
        BATCH = 100

        def execute
          total = 0
          500.times do
            moved = Billing.call(:roll_up_usage, V1::RollUpUsageRequest.new(limit: BATCH)).merchants
            total += moved
            Temporalio::Activity::Context.current.heartbeat(total)
            break if moved.zero?
          end
          total
        end
      end

      ACTIVITIES = [CoreGetPlanChange, CoreGetBillingRefs, CoreRecordBillingCustomer, CoreRecordCheckoutSession,
                    CoreApplySubscriptionSnapshot, CoreApplyInvoiceSnapshot, CoreListUsageCharges, CoreRecordUsageCharge,
                    CoreListAccountsToSync, CoreRollUpUsage].freeze

      # Steps shared by the workflows and by Stripe's events. They run inside a
      # workflow and are safe to repeat.
      module Steps
        module_function

        def core(activity, *input) = Temporalio::Workflow.execute_activity(activity, *input, **CORE)

        def stripe(activity, input) = Temporalio::Workflow.execute_activity(activity, input, **BACKGROUND)

        def sync_subscription(subscription_id)
          apply_subscription(stripe("StripeRetrieveSubscription", { "subscription_id" => subscription_id }))
        end

        # read: what StripeRetrieveSubscription returned.
        def apply_subscription(read)
          state = core("CoreApplySubscriptionSnapshot", read.slice("snapshot", "observed_at"))
          return state unless state["account_id"]

          if state["has_usage_to_bill"]
            bill_usage(state["account_id"], draft_invoice_id: read["draft_invoice_id"],
                                            subscription_live: !ENDED.include?(read.fetch("snapshot").fetch("status")))
          end
          sync_invoice(read["invoice_id"]) if read["invoice_id"]
          state
        end

        def bill_usage(account_id, draft_invoice_id:, subscription_live:)
          core("CoreListUsageCharges", account_id).each do |charge|
            item = stripe("StripeBillUsage", { **charge, "draft_invoice_id" => draft_invoice_id,
                                                         "subscription_live" => subscription_live })
            core("CoreRecordUsageCharge", { "period_id" => charge.fetch("period_id"),
                                            "stripe_invoice_item_id" => item.fetch("invoice_item_id") })
          end
        end

        def sync_invoice(invoice_id)
          core("CoreApplyInvoiceSnapshot", stripe("StripeRetrieveInvoice", { "invoice_id" => invoice_id }))
        end
      end

      # Moves an account to a plan. Input: {account_id, plan_code, return_url}.
      # Returns {"status" => "redirect", "url"} when the customer has to pay on
      # Stripe's page, or {"status" => "changed"} once core knows the result
      # ("unchanged" when there was nothing to do). A refused card fails with
      # StripeCardError as the cause, and nothing has changed.
      #
      # One runs per account at a time (id), so two tabs cannot subscribe twice.
      class ChangePlan < Temporalio::Workflow::Definition
        workflow_name "BillingChangePlan"

        def self.workflow_id(account_id) = "billing-change-#{account_id}"

        def execute(input)
          change = plan_change(input)
          if change["kind"] == "checkout" && change["checkout_session_id"] && settle_checkout(change)
            change = plan_change(input) # they paid the open one after all
          end
          case change.fetch("kind")
          when "none" then { "status" => "unchanged" }
          when "checkout" then checkout(change, input.fetch("return_url"))
          else update(change)
          end
        end

        private

        def plan_change(input) = Steps.core("CoreGetPlanChange", input.slice("account_id", "plan_code"))
        def stripe(activity, input) = Temporalio::Workflow.execute_activity(activity, input, **WAITING)
        def price_id(plan) = stripe("StripeEnsurePlanPrice", plan).fetch("price_id")

        # Closes the page opened earlier. True when it had been paid.
        def settle_checkout(change)
          closed = stripe("StripeCloseCheckoutSession", change.slice("checkout_session_id"))
          return false unless closed["subscription_id"]

          Steps.sync_subscription(closed["subscription_id"])
          true
        end

        def checkout(change, return_url)
          account_id = change.fetch("account_id")
          session = stripe("StripeCreateCheckoutSession", {
                             "account_id" => account_id, "customer_id" => customer(change),
                             "price_id" => price_id(change["plan"]),
                             "success_url" => "#{return_url}?checkout=success", "cancel_url" => return_url,
                             "idempotency_key" => idempotency_key
                           })
          Steps.core("CoreRecordCheckoutSession", { "account_id" => account_id, "checkout_session_id" => session.fetch("id") })
          { "status" => "redirect", "url" => session.fetch("url") }
        end

        def customer(change)
          return change["stripe_customer_id"] if change["stripe_customer_id"]

          created = stripe("StripeCreateBillingCustomer", change.slice("account_id", "name", "email"))
          Steps.core("CoreRecordBillingCustomer", { "account_id" => change["account_id"],
                                                    "stripe_customer_id" => created.fetch("customer_id") })
        end

        def update(change)
          kind = change.fetch("kind")
          input = { "subscription_id" => change.fetch("stripe_subscription_id"), "change" => kind,
                    "idempotency_key" => idempotency_key }
          input["price_id"] = price_id(change["plan"]) unless kind == "cancel"
          input["current_price_id"] = price_id(change["current_plan"]) if kind == "upgrade" && change["has_pending_change"]
          Steps.apply_subscription(stripe("StripeUpdateSubscription", input))
          { "status" => "changed" }
        end

        def idempotency_key = "jwallet-billing-#{Temporalio::Workflow.info.run_id}"
      end

      # A link to Stripe's page for cards and invoices. Input: {account_id,
      # return_url}. Returns the url, or nil for an account that never paid.
      class OpenPortal < Temporalio::Workflow::Definition
        workflow_name "BillingOpenPortal"

        def execute(input)
          customer_id = Steps.core("CoreGetBillingRefs", input.fetch("account_id"))["stripe_customer_id"] or return
          Temporalio::Workflow.execute_activity(
            "StripeCreatePortalSession", { "customer_id" => customer_id, "return_url" => input.fetch("return_url") }, **WAITING
          ).fetch("url")
        end
      end

      # Reads an account's subscription and latest invoice from Stripe again.
      # The billing page starts it when the customer comes back from Stripe,
      # so they need not wait for the webhook. Input: account_id.
      class Sync < Temporalio::Workflow::Definition
        workflow_name "BillingSync"

        def self.workflow_id(account_id) = "billing-sync-#{account_id}"

        def execute(account_id)
          refs = Steps.core("CoreGetBillingRefs", account_id)
          subscription_id = refs["stripe_subscription_id"] || paid_checkout(refs["checkout_session_id"])
          return Steps.sync_subscription(subscription_id) if subscription_id

          # The subscription has ended; its last usage may still be unbilled.
          Steps.bill_usage(account_id, draft_invoice_id: nil, subscription_live: false)
        end

        private

        def paid_checkout(session_id)
          return unless session_id

          Steps.stripe("StripeRetrieveCheckoutSession", { "checkout_session_id" => session_id })["subscription_id"]
        end
      end

      # Run by the billing schedule: counts usage, then syncs the accounts
      # core is unsure about. One account's trouble does not hold up others.
      class Sweep < Temporalio::Workflow::Definition
        workflow_name "BillingSweep"

        ROLL_UP = { start_to_close_timeout: 900, heartbeat_timeout: 60,
                    retry_policy: Temporalio::RetryPolicy.new(max_attempts: 3) }.freeze

        def execute
          usage = Temporalio::Workflow.execute_activity(CoreRollUpUsage, **ROLL_UP)
          synced = Steps.core("CoreListAccountsToSync").count { sync(it) }
          { "usage" => usage, "synced" => synced }
        end

        private

        def sync(account_id)
          Temporalio::Workflow.execute_child_workflow(Sync, account_id, id: Sync.workflow_id(account_id), execution_timeout: 300)
          true
        rescue Temporalio::Error::ChildWorkflowError, Temporalio::Error::WorkflowAlreadyStartedError => e
          Temporalio::Workflow.logger.warn("billing account #{account_id} not synced: #{e.message}")
          false
        end
      end

      WORKFLOWS = [ChangePlan, OpenPortal, Sync, Sweep].freeze
    end
  end
end
