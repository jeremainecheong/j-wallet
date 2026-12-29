# frozen_string_literal: true

module Reports
  # What jwallet held for a shop before some days and after them, by where the
  # money was: the two ends of its statement. Counted from the first day the
  # shop ever had, so an end is the ledger's balance and not a running guess.
  module Statement
    BEGINNING = Date.new(2020, 1, 1)
    SQL = <<~SQL
      SELECT purpose, COALESCE(sum(change) FILTER (WHERE day < :first), 0)::INT8 AS opening, sum(change)::INT8 AS closing
        FROM rows GROUP BY 1 ORDER BY 1
    SQL

    module_function

    # {opening:, closing:, accounts: [{purpose:, opening:, closing:}]}
    def ends(db, merchant_id:, state:, from:, to:, currency:)
      span = Span.new(db, merchant_id:, state:, from: BEGINNING, to:, currency:)
      accounts = span.fetch(:accounts, SQL, first: from).reject { it[:opening].zero? && it[:closing].zero? }
      { opening: accounts.sum { it[:opening] }, closing: accounts.sum { it[:closing] }, accounts: }
    end
  end
end
