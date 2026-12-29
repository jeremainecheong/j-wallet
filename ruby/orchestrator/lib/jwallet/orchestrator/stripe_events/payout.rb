# frozen_string_literal: true

require "temporalio/retry_policy"
require_relative "helpers"

module Jwallet
  module Orchestrator
    module StripeEvents
      # payout.* on a connected account, for payouts J-Wallet made: wakes the
      # PayoutWorkflow named in the payout's metadata. A bank can return a
      # payout after that workflow has stopped listening; then it is started
      # again to bring the money back.
      module Payout
        FAILURES = %w[payout.failed payout.canceled].freeze

        def self.call(event)
          metadata = Helpers.metadata(event)
          workflow_id = metadata["jwallet_workflow_id"] or return # not ours (e.g. made in the Dashboard)
          return if Helpers.signal(workflow_id, event)
          return unless FAILURES.include?(event["type"]) && metadata["jwallet_payout_id"]

          Temporalio::Workflow.execute_activity(
            "ReopenPayout", { "payout_id" => metadata["jwallet_payout_id"], "workflow_id" => workflow_id, "event" => event },
            start_to_close_timeout: 30,
            retry_policy: Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)
          )
        end
      end
    end
  end
end
