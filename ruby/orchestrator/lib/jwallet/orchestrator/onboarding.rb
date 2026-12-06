# frozen_string_literal: true

require_relative "../orchestrator"
require_relative "workflows/merchant_onboarding"

module Jwallet
  module Orchestrator
    # Entry points for callers holding a Temporal client (edge_api, ops tools).
    module Onboarding
      module_function

      # Starts onboarding after core accepted the merchant's application.
      # Starting again while it runs is a no-op.
      def start(client, merchant_id)
        client.start_workflow(
          Workflows::MerchantOnboarding, { "merchant_id" => merchant_id },
          id: Workflows::MerchantOnboarding.workflow_id(merchant_id), task_queue: TASK_QUEUE,
          id_conflict_policy: Temporalio::WorkflowIDConflictPolicy::USE_EXISTING
        )
      end

      # Returns {"url", "expires_at"} to send the merchant to Stripe's form.
      def onboarding_link(client, merchant_id, return_url:, refresh_url:)
        client.workflow_handle(Workflows::MerchantOnboarding.workflow_id(merchant_id))
              .execute_update(Workflows::MerchantOnboarding.onboarding_link, { "return_url" => return_url,
                                                                               "refresh_url" => refresh_url })
      end
    end
  end
end
