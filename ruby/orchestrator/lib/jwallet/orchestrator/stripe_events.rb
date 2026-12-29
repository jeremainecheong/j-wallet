# frozen_string_literal: true

require "temporalio/workflow"
require_relative "stripe_events/helpers"
require_relative "stripe_events/payment_intent"
require_relative "stripe_events/dispute"
require_relative "stripe_events/refund"
require_relative "stripe_events/payout"
require_relative "stripe_events/by_workflow_metadata"
require_relative "stripe_events/connected_account"
require_relative "stripe_events/identity_session"
require_relative "stripe_events/billing"

module Jwallet
  module Orchestrator
    # Routes stored Stripe webhook events to the code that applies them.
    #
    # A handler is a module with self.call(event) that runs inside
    # StripeEventWorkflow, so it may run activities and signal workflows but
    # must not do I/O itself. It must be idempotent. The event is a Hash:
    #   {"stripe_event_id", "type", "object_id", "account", "object"}
    #
    # To route a new family of events, add a handler under stripe_events/ and
    # one line here. The first matching prefix wins; events matching none go to
    # ByWorkflowMetadata, which signals metadata.jwallet_workflow_id if set.
    module StripeEvents
      ROUTES = {
        "payment_intent." => PaymentIntent,
        "charge.dispute." => Dispute,
        "refund." => Refund,
        "payout." => Payout,
        "account." => ConnectedAccount,
        "capability." => ConnectedAccount,
        "identity.verification_session." => IdentitySession,
        "customer.subscription." => Billing,
        "checkout.session." => Billing,
        "invoice." => Billing
      }.freeze

      def self.handler_for(type)
        ROUTES.find { |prefix, _| type.start_with?(prefix) }&.last || ByWorkflowMetadata
      end
    end
  end
end
