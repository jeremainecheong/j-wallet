# frozen_string_literal: true

module Jwallet
  module Orchestrator
    TASK_QUEUE = "jwallet-core"
    # Stripe activities run on their own queue in stripe_bridge, so Stripe rate
    # limits and outages never starve core activities.
    STRIPE_TASK_QUEUE = "stripe"
  end
end
