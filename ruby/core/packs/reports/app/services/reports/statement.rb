# frozen_string_literal: true

module Reports
  # What jwallet held for a shop before some days and after them, by where the
  # money was: the two ends of its statement. Counted from the first day the
  # shop ever had, so an end is the ledger's balance and not a running guess.
  module Statement
    BEGINNING = Date.new(2020, 1, 1)

    module_function

    # {opening:, closing:, accounts: [{purpose:, opening:, closing:}]}. span begins at BEGINNING.
    def ends(span, from:)
      accounts = span.ends(from).reject { it[:opening].zero? && it[:closing].zero? }
      { opening: accounts.sum { it[:opening] }, closing: accounts.sum { it[:closing] }, accounts: }
    end
  end
end
