# frozen_string_literal: true

require_relative "base"

module Jwallet
  module StripeBridge
    module Activities
      # Refund activities for RefundWorkflow. Each returns the Stripe Refund
      # as a plain Hash (string keys).
      #
      # The idempotency key is derived from core's refund id, which is
      # committed before the workflow starts, so a retry after a lost
      # response returns the same refund instead of refunding twice.
      class CreateRefund < Base
        activity_name "StripeCreateRefund"

        # input: refund_id, payment_intent_id, amount_minor, reason (optional:
        # duplicate, fraudulent, requested_by_customer)
        def execute(input)
          refund_id = fetch(input, :refund_id)
          params = {
            payment_intent: fetch(input, :payment_intent_id),
            amount: Integer(fetch(input, :amount_minor)),
            reason: optional(input, :reason),
            metadata: { jwallet_refund_id: refund_id }
          }.compact
          stripe_call(idempotency_key: "refund-#{refund_id}") do |client, opts|
            Base.plain(client.v1.refunds.create(params, opts))
          end
        end
      end

      class RetrieveRefund < Base
        activity_name "StripeRetrieveRefund"

        def execute(input)
          id = fetch(input, :stripe_refund_id)
          stripe_call { |client, opts| Base.plain(client.v1.refunds.retrieve(id, {}, opts)) }
        end
      end
    end
  end
end
