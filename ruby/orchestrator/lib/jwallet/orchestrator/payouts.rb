# frozen_string_literal: true

require_relative "payouts/core_activities"
require_relative "payouts/payout_workflow"
require_relative "payouts/reopen"
require_relative "payouts/schedule_workflow"

module Jwallet
  module Orchestrator
    # Merchant payouts: the scheduler, the per-payout workflow and the core
    # activities they call. The Stripe activities run in stripe_bridge.
    module Payouts
      WORKFLOWS = [PayoutWorkflow, PayoutScheduleWorkflow].freeze
      ACTIVITIES = [*CoreActivities::ALL, Reopen].freeze
    end
  end
end
