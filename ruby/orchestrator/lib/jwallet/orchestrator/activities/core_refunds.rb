# frozen_string_literal: true

require "temporalio/activity"
require_relative "../core_client"
require_relative "../refunds_client"

module Jwallet
  module Orchestrator
    module Activities
      # Thin activities over RefundsClient. Core's refund RPCs are idempotent,
      # so Temporal may retry them freely.
      class CoreRefundActivity < Temporalio::Activity::Definition
        def initialize(refunds: RefundsClient.new)
          super()
          @refunds = refunds
        end

        private

        attr_reader :refunds

        def args(input, *keys) = keys.to_h { |k| [k, input[k.to_s]] }
      end

      class CoreAttachStripeRefund < CoreRefundActivity
        activity_name "CoreAttachStripeRefund"

        def execute(input) = refunds.attach_stripe_refund(**args(input, :refund_id, :stripe_refund_id))
      end

      class CoreCompleteCardRefund < CoreRefundActivity
        activity_name "CoreCompleteCardRefund"

        def execute(input) = refunds.complete_card_refund(**args(input, :refund_id, :stripe_refund_id))
      end

      class CoreFailCardRefund < CoreRefundActivity
        activity_name "CoreFailCardRefund"

        def execute(input) = refunds.fail_card_refund(**args(input, :refund_id, :failure_reason))
      end
    end
  end
end
