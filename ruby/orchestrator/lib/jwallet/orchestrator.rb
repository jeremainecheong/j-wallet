# frozen_string_literal: true

require "jwallet/shared"

module Jwallet
  module Orchestrator
    TASK_QUEUE = "jwallet-core"
    # Stripe activities run on their own queue in stripe_bridge, so Stripe rate
    # limits and outages never starve core activities.
    STRIPE_TASK_QUEUE = "stripe"

    class << self
      # Process-wide database for activities (as the ruby_core role).
      def db
        @db ||= Jwallet::Shared::Db.connect
      end

      attr_writer :db

      # A Temporal client for activities that start or signal other workflows
      # (workflow code itself must use Temporalio::Workflow instead).
      def temporal_client
        @temporal_client ||= begin
          require "temporalio/client"
          Temporalio::Client.connect(ENV.fetch("TEMPORAL_ADDRESS", "localhost:7233"), "default")
        end
      end
    end
  end
end
