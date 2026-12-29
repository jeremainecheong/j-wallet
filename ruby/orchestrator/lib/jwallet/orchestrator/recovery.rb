# frozen_string_literal: true

require_relative "recovery/card_payments"
require_relative "recovery/refunds"
require_relative "recovery/payouts"
require_relative "recovery/disputes"
require_relative "recovery/funding_plans"
require_relative "recovery/rewards"
require_relative "recovery/shop_messages"
require_relative "recovery/sweep_workflow"

module Jwallet
  module Orchestrator
    # Finds money work that core still counts as unfinished and makes sure a
    # workflow is carrying it.
    #
    # Core commits first and a workflow does the rest, so the two can come
    # apart: the start was lost after core committed, the workflow failed on an
    # error it could not handle, or Temporal lost it. Core's rows are the
    # truth about what is unfinished. Every few minutes the sweep walks them
    # and starts each one's workflow under the one id that work can have:
    #
    #   running already       Temporal refuses the second start; nothing happens
    #   lost, failed or gone  a new run resumes from what core and Stripe say
    #
    # That is only safe because every workflow here resumes: it looks up what
    # already exists at Stripe before it creates anything (see each workflow).
    module Recovery
      WORKFLOWS = [SweepWorkflow].freeze
      ACTIVITIES = [CardPayments, Refunds, Payouts, Disputes, FundingPlans, Rewards, ShopMessages].freeze
    end
  end
end
