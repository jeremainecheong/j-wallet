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
    end
  end
end
