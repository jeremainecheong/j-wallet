# frozen_string_literal: true

require "temporalio/retry_policy"
require_relative "helpers"

module Jwallet
  module Orchestrator
    module StripeEvents
      # refund.* for J-Wallet card refunds. A final status is applied in core
      # straight from the event (core's refund callbacks are idempotent and
      # reject a contradictory outcome), then the refund's workflow is woken
      # in case it is still waiting.
      module Refund
        RETRY = Temporalio::RetryPolicy.new(initial_interval: 1, backoff_coefficient: 2.0, max_interval: 30)

        def self.call(event)
          refund = event.fetch("object")
          refund_id = Helpers.metadata(event)["jwallet_refund_id"]
          return unless refund_id # not a J-Wallet refund (e.g. made in the Dashboard)

          apply(refund_id, refund)
          Helpers.signal("refund-#{refund_id}", event.slice("stripe_event_id", "type"))
        end

        def self.apply(refund_id, refund)
          case refund["status"]
          when "succeeded"
            core("CoreCompleteCardRefund", "refund_id" => refund_id, "stripe_refund_id" => refund["id"])
          when "failed", "canceled"
            core("CoreFailCardRefund", "refund_id" => refund_id,
                                       "failure_reason" => refund["failure_reason"] || refund["status"])
          end
        end

        def self.core(activity, input)
          Temporalio::Workflow.execute_activity(activity, input, start_to_close_timeout: 30, retry_policy: RETRY)
        end
      end
    end
  end
end
