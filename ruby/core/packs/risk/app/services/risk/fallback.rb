# frozen_string_literal: true

module Risk
  # When the facts cannot be read, the amount decides alone: everyday amounts
  # go ahead, so shops keep selling, and large ones wait for a person. A
  # payout always waits: the shop's money is safe where it is, and the next
  # run takes it.
  module Fallback
    GOES_AHEAD = { "card_payment" => 200_00, "wallet_payment" => 500_00, "top_up" => 200_00, "transfer" => 200_00 }.freeze

    def self.call(attempt)
      return Verdict.of("ALLOW") if attempt.amount <= GOES_AHEAD.fetch(attempt.operation, 0)

      Verdict.for_reason("HOLD", "not_checked", "We could not check this one, and the amount is large", score: Judge::HOLD_AT)
    end
  end
end
