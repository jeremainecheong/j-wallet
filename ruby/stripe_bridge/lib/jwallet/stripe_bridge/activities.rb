# frozen_string_literal: true

require_relative "activities/base"
require_relative "activities/payment_intents"
require_relative "activities/payouts"
require_relative "activities/disputes"
require_relative "activities/refunds"

module Jwallet
  module StripeBridge
    module Activities
      # Every Stripe activity the bridge worker serves on TASK_QUEUE. Add one
      # line per new activity class.
      ALL = [
        CreatePaymentIntent,
        RetrievePaymentIntent,
        FindPaymentIntent,
        CapturePaymentIntent,
        CancelPaymentIntent,
        CreateTransfer,
        CreatePayout,
        RetrievePayout,
        CreateTransferReversal,
        RetrieveDispute,
        UpdateDispute,
        CloseDispute,
        CreateRefund,
        RetrieveRefund
      ].freeze

      # Instances for a worker; they share one Stripe client.
      def self.build(client: StripeBridge.client)
        ALL.map { |klass| klass.new(client:) }
      end
    end
  end
end
