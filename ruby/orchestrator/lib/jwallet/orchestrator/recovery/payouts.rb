# frozen_string_literal: true

require_relative "sweeper"

module Jwallet
  module Orchestrator
    module Recovery
      # Payouts that are neither paid nor back in the merchant's balance:
      # PENDING (no transfer yet), TRANSFERRED (Stripe has not said paid) and
      # FAILED (the money is not back yet). The payout keeps the id of its
      # workflow, so a resumed run and the original can never run side by side.
      class Payouts < Sweeper
        activity_name "RecoverPayouts"

        PAYOUTS = Sequel[:funds][:payouts]
        UNFINISHED = %w[PENDING TRANSFERRED FAILED].freeze

        private

        def unfinished(min_age)
          db[PAYOUTS].where(status: UNFINISHED).where(older_than(:updated_at, min_age))
        end

        def resume(row)
          start("PayoutWorkflow", { "payout_id" => row[:id] }, id: row[:workflow_id] || "payout-#{row[:id]}")
        end
      end
    end
  end
end
