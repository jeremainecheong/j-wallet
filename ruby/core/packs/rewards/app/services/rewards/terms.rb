# frozen_string_literal: true

module Rewards
  # What a purchase earns under a program. The web app shows buyers the same
  # sums before they pay (web/lib/rewards.ts); change both together.
  module Terms
    module_function

    def earns?(program, paid) = paid.positive? && paid >= program[:min_purchase]

    # Rounded down, so splitting an order never earns more.
    def cashback(program, paid) = paid * program[:percent_bps] / 10_000

    # What a visit that pays this much earns: {stamp:, stamps: on the card
    # afterwards, earned: minor units}. program is nil when rewards are off.
    def outcome(program, stamps:, paid:)
      nothing = { stamp: 0, stamps:, earned: 0 }
      return nothing unless program && earns?(program, paid)
      return { **nothing, earned: cashback(program, paid) } if program[:kind] == "CASHBACK"

      full = Programs.stamps_needed(program)
      return { stamp: 1, stamps: stamps + 1, earned: 0 } if stamps + 1 < full

      { stamp: 1, stamps: stamps + 1 - full, earned: program[:reward_amount] }
    end
  end
end
