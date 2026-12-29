# frozen_string_literal: true

module Rewards
  # What a purchase earns under a program. The web app shows buyers the same
  # sums before they pay (web/lib/rewards.ts); change both together.
  module Terms
    module_function

    def earns?(program, paid) = paid.positive? && paid >= program[:min_purchase]

    # Rounded down, so splitting an order never earns more.
    def cashback(program, paid) = paid * program[:percent_bps] / 10_000
  end
end
