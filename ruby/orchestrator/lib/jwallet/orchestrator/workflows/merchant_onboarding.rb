# frozen_string_literal: true

require "temporalio/workflow"
require_relative "../../orchestrator"

module Jwallet
  module Orchestrator
    module Workflows
      # Onboards one merchant: creates its Stripe connected account once,
      # hands out onboarding links, and keeps core's view of the account in
      # step with Stripe until the merchant is verified or rejected.
      #
      # Id: merchant-onboarding-<merchant_id>. Each Stripe account webhook
      # arrives as signal "stripe_event"; the workflow then re-reads the whole
      # account, so late, duplicate or out-of-order events are harmless. A
      # daily re-read covers missed webhooks. After the workflow ends, the
      # Stripe event handler applies later changes itself.
      class MerchantOnboarding < Temporalio::Workflow::Definition
        FINAL_STATUSES = %w[VERIFIED REJECTED].freeze
        RESYNC_EVERY = 24 * 60 * 60
        GIVE_UP_AFTER = 30 * 24 * 60 * 60
        CONTINUE_AS_NEW_AFTER = 200

        CORE = { start_to_close_timeout: 30, retry_policy: Temporalio::RetryPolicy.new(max_interval: 60) }.freeze
        STRIPE = { task_queue: STRIPE_TASK_QUEUE, start_to_close_timeout: 30,
                   retry_policy: Temporalio::RetryPolicy.new(max_interval: 300) }.freeze

        def self.workflow_id(merchant_id) = "merchant-onboarding-#{merchant_id}"

        workflow_query_attr_reader :state

        def initialize
          super
          @pending_events = 0
          @state = { "verification_status" => "ACCOUNT_PENDING", "stripe_account_id" => nil }
        end

        # Input: {"merchant_id" => ..., "started_at" => (set on continue-as-new)}.
        def execute(input)
          @merchant_id = input.fetch("merchant_id")
          started_at = input["started_at"] || Temporalio::Workflow.now.to_f
          @account_id = @state["stripe_account_id"] = ensure_account
          sync
          CONTINUE_AS_NEW_AFTER.times do
            return @state if FINAL_STATUSES.include?(@state["verification_status"])
            return @state.merge("gave_up" => true) if Temporalio::Workflow.now.to_f - started_at > GIVE_UP_AFTER

            wait_for_event
            sync
          end
          raise Temporalio::Workflow::ContinueAsNewError.new({ "merchant_id" => @merchant_id, "started_at" => started_at })
        end

        workflow_signal
        def stripe_event(_event)
          @pending_events += 1
        end

        # Returns {"url", "expires_at"} for Stripe's hosted onboarding form.
        # Links expire within minutes, so one is made per request.
        workflow_update
        def onboarding_link(input)
          Temporalio::Workflow.wait_condition { @account_id }
          Temporalio::Workflow.execute_activity(
            "StripeCreateAccountLink",
            { "account_id" => @account_id, "return_url" => input.fetch("return_url"),
              "refresh_url" => input.fetch("refresh_url") },
            **STRIPE
          )
        end

        private

        def ensure_account
          request = core("CoreGetConnectedAccountRequest", @merchant_id)
          return request["stripe_account_id"] unless request["stripe_account_id"].to_s.empty?

          workflow_id = self.class.workflow_id(@merchant_id)
          created = Temporalio::Workflow.execute_activity("StripeCreateConnectedAccount",
                                                          request.merge("workflow_id" => workflow_id), **STRIPE)
          core("CoreRecordConnectedAccount",
               { "merchant_id" => @merchant_id, "stripe_account_id" => created.fetch("account_id") })
          created.fetch("account_id")
        end

        def sync
          @pending_events = 0
          read = Temporalio::Workflow.execute_activity("StripeRetrieveAccount", { "account_id" => @account_id }, **STRIPE)
          @state = core("CoreApplyAccountSnapshot", read)
        end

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
