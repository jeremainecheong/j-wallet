# frozen_string_literal: true

require_relative "../billing"

module Jwallet
  module Orchestrator
    module StripeEvents
      # J-Wallet's own subscriptions and invoices. The object is read again
      # from Stripe instead of trusting the event's copy, so events may come
      # twice or out of order. A subscription or invoice that belongs to no
      # billing account changes nothing.
      module Billing
        module_function

        # event: {stripe_event_id, type, object_id, account, object}.
        def call(event)
          object = event["object"] || {}
          case object["object"]
          when "subscription" then Orchestrator::Billing::Steps.sync_subscription(object.fetch("id"))
          # An upcoming invoice is only a preview and has no id.
          when "invoice" then Orchestrator::Billing::Steps.sync_invoice(object["id"]) if object["id"]
          when "checkout.session"
            Orchestrator::Billing::Steps.sync_subscription(object["subscription"]) if object["subscription"]
          end
        end
      end
    end
  end
end
