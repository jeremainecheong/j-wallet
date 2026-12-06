# frozen_string_literal: true

require "temporalio/retry_policy"
require_relative "helpers"

module Jwallet
  module Orchestrator
    module StripeEvents
      # payment_intent.* for card payment attempts: core applies the event
      # (forward-only, so a late or duplicate event is a no-op), then the
      # attempt's PaymentWorkflow is woken to re-read its state.
      module PaymentIntent
        def self.call(event)
          attempt_id = Helpers.metadata(event)["jwallet_attempt_id"]
          return unless attempt_id # not a J-Wallet attempt (e.g. made in the Dashboard)

          Temporalio::Workflow.execute_activity(
            "CoreApplyStripeEvent", { "stripe_event_id" => event.fetch("stripe_event_id") },
            start_to_close_timeout: 30,
            retry_policy: Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)
          )
          Helpers.signal("card-payment-#{attempt_id}", event.slice("stripe_event_id", "type"))
        end
      end
    end
  end
end
