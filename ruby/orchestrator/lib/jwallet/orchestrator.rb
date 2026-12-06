# frozen_string_literal: true

module Jwallet
  module Orchestrator
    TASK_QUEUE = "jwallet-core"
    # Stripe activities run on their own queue in stripe_bridge, so Stripe rate
    # limits and outages never starve core activities.
    STRIPE_TASK_QUEUE = "stripe"

    # A Temporal client for activities that start or signal other workflows
    # (workflow code itself must use Temporalio::Workflow instead).
    def self.temporal_client
      @temporal_client ||= begin
        require "temporalio/client"
        Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS", "localhost:7233"), "default")
      end
    end
  end
end
