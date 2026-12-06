# frozen_string_literal: true

require "stripe"

module Jwallet
  # The only code in J-Wallet that talks to Stripe. Stripe calls run as
  # Temporal activities on their own task queue, so Stripe's rate limits and
  # outages never starve core work, and Temporal (not the Stripe gem) owns
  # retries. Webhooks arrive through WebhookApp.
  module StripeBridge
    TASK_QUEUE = "stripe"

    # The gem's own retries are switched off: a retry that Temporal cannot see
    # would hide time and attempts from the workflow's timeouts.
    Stripe.max_network_retries = 0

    module_function

    # A client built from STRIPE_SECRET_KEY. STRIPE_API_BASE points it at the
    # Stripe fake in tests and local runs.
    def client(api_key: ENV.fetch("STRIPE_SECRET_KEY"), api_base: ENV.fetch("STRIPE_API_BASE", nil))
      unless api_key.start_with?("sk_test_", "rk_test_")
        raise ArgumentError, "J-Wallet only runs against Stripe sandbox (test mode) keys"
      end

      Stripe::StripeClient.new(api_key, api_base:)
    end
  end
end

require_relative "stripe_bridge/activities"
