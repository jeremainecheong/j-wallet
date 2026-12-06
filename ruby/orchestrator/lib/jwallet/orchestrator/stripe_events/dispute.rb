# frozen_string_literal: true

require "temporalio/retry_policy"
require "temporalio/workflow"

module Jwallet
  module Orchestrator
    module StripeEvents
      # charge.dispute.* (created, updated, funds_withdrawn, funds_reinstated,
      # closed): core applies the dispute object (once per event, forward
      # only, money derived from the object), then the case's DisputeWorkflow
      # is woken, or started if this is the first event.
      module Dispute
        RETRY = Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)

        def self.call(event)
          dispute = Temporalio::Workflow.execute_activity(
            "CoreApplyStripeDispute",
            { "dispute" => event.fetch("object"), "stripe_event_id" => event.fetch("stripe_event_id") },
            start_to_close_timeout: 30, retry_policy: RETRY
          )
          Temporalio::Workflow.execute_activity(
            "SignalDisputeWorkflow",
            { "dispute_id" => dispute.fetch("dispute_id"), "stripe_dispute_id" => dispute.fetch("stripe_dispute_id"),
              "event" => event.slice("stripe_event_id", "type") },
            start_to_close_timeout: 30, retry_policy: RETRY
          )
        end
      end
    end
  end
end
