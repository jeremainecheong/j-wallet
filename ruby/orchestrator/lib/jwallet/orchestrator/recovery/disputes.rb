# frozen_string_literal: true

require_relative "sweeper"

module Jwallet
  module Orchestrator
    module Recovery
      # Open dispute cases. Each needs its DisputeWorkflow until Stripe closes
      # it: that is what submits the merchant's draft before the deadline and
      # re-reads the case when a webhook is lost.
      class Disputes < Sweeper
        activity_name "RecoverDisputes"

        DISPUTES = Sequel[:cases][:disputes]
        OPEN = %w[WARNING_NEEDS_RESPONSE WARNING_UNDER_REVIEW NEEDS_RESPONSE UNDER_REVIEW].freeze

        private

        def unfinished(min_age)
          db[DISPUTES].where(status: OPEN).where(older_than(:updated_at, min_age)).select(:id, :stripe_dispute_id)
        end

        def resume(row)
          start("DisputeWorkflow", { "dispute_id" => row[:id], "stripe_dispute_id" => row[:stripe_dispute_id] },
                id: "dispute-#{row[:stripe_dispute_id]}")
        end
      end
    end
  end
end
