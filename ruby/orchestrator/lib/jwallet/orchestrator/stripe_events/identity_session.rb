# frozen_string_literal: true

require "temporalio/workflow"
require_relative "helpers"
require_relative "../workflows/buyer_verification"

module Jwallet
  module Orchestrator
    module StripeEvents
      # identity.verification_session.* events for buyer identity checks.
      # While the check's BuyerVerification workflow runs, it is signalled and
      # re-reads the session itself. Once it has ended, the handler re-reads
      # the session and applies it to core directly. Either way the session is
      # read fresh, so running twice is harmless.
      module IdentitySession
        module_function

        # event: {stripe_event_id, type, object_id, account, object}.
        def call(event)
          session_id = event.dig("object", "id").to_s
          return unless session_id.start_with?("vs_")

          workflow_id = Helpers.metadata(event)["jwallet_workflow_id"]
          return if workflow_id && Helpers.signal(workflow_id, event.slice("stripe_event_id", "type"))

          read = Temporalio::Workflow.execute_activity("StripeRetrieveVerificationSession", { "session_id" => session_id },
                                                       **Workflows::BuyerVerification::STRIPE)
          Temporalio::Workflow.execute_activity("CoreApplyVerificationSnapshot", read.slice("snapshot", "observed_at"),
                                                **Workflows::BuyerVerification::CORE)
        end
      end
    end
  end
end
