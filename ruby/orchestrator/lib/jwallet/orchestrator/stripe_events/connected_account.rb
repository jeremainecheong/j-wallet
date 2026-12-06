# frozen_string_literal: true

require "temporalio/workflow"
require_relative "../workflows/merchant_onboarding"

module Jwallet
  module Orchestrator
    module StripeEvents
      # account.* and capability.* events for merchants' connected accounts.
      # While the merchant's onboarding workflow runs, it is signalled and
      # re-reads the account itself. Once it has ended, the handler re-reads
      # the account and applies it to core directly. Either way the whole
      # account is read fresh, so the event's own copy is never trusted for
      # ordering, and running twice is harmless.
      module ConnectedAccount
        module_function

        # event: {stripe_event_id, type, object_id, account, object}.
        def call(event)
          account_id = account_id(event) or return
          merchant_id = merchant_id(event, account_id) or return

          workflow_id = Workflows::MerchantOnboarding.workflow_id(merchant_id)
          begin
            Temporalio::Workflow.external_workflow_handle(workflow_id)
                                .signal(:stripe_event, event.slice("stripe_event_id", "type"))
          rescue Temporalio::Error => e
            Temporalio::Workflow.logger.info("#{workflow_id} not running (#{e.class}), applying the account directly")
            apply_directly(account_id)
          end
        end

        def account_id(event)
          return event["account"] if event["account"].to_s.start_with?("acct_")

          object = event["object"] || {}
          object["id"] if event["type"].to_s.start_with?("account.") && object["id"].to_s.start_with?("acct_")
        end

        def merchant_id(event, account_id)
          from_metadata = event.dig("object", "metadata", "jwallet_merchant_id")
          return from_metadata if from_metadata && event.dig("object", "id") == account_id

          Temporalio::Workflow.execute_activity("CoreFindMerchantByAccount", account_id, **Workflows::MerchantOnboarding::CORE)
        end

        def apply_directly(account_id)
          read = Temporalio::Workflow.execute_activity("StripeRetrieveAccount", { "account_id" => account_id },
                                                       **Workflows::MerchantOnboarding::STRIPE)
          Temporalio::Workflow.execute_activity("CoreApplyAccountSnapshot", read, **Workflows::MerchantOnboarding::CORE)
        end
      end
    end
  end
end
