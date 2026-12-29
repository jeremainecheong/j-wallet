# frozen_string_literal: true

module Reports
  # A shop's days as entries for its bookkeeping. Each entry adds up to zero:
  # debits are above it, credits below. What jwallet holds for the shop is an
  # account of its own (BALANCE), and a payout is left out, because the bank's
  # statement brings it: it is a transfer from BALANCE to the bank.
  class Journal
    # What the shop earned on a line of an order, by its kind. The rest is SALES, or REFUNDS once given back.
    KINDS = { "TIP" => "TIPS", "SHIPPING" => "SHIPPING", "GIFT_CARD" => "GIFT_CARDS" }.freeze

    MONEY = "SELECT %<day>s AS day, type, #{Sales::SUMS} FROM rows GROUP BY 1, 2".freeze
    SOLD = "SELECT %<day>s AS day, kind, tax_name, refunded, sum(amount)::INT8 AS amount, sum(tax)::INT8 AS tax " \
           "FROM rows GROUP BY 1, 2, 3, 4"

    # What the shop owes on gift cards and deals it sold.
    OWED = "SELECT %<day>s AS day, sum(change)::INT8 AS amount FROM rows WHERE purpose = 'prepaid' GROUP BY 1"

    class DoesNotBalance < StandardError; end

    # by: DAY for an entry a day, MONTH for one over the whole span, on its last day.
    def initialize(span, by:)
      @span = span
      @day = by == "DAY" ? "day" : "'#{span.to.iso8601}'::DATE"
    end

    # [{day:, lines: [{account:, name:, amount:}]}], the first day first. name is the tax's.
    def call
      money = @span.fetch(:hours, format(MONEY, day: @day)).group_by { it[:day] }
      sold = @span.fetch(:items, format(SOLD, day: @day)).group_by { it[:day] }
      owed = @span.fetch(:accounts, format(OWED, day: @day)).to_h { it.values_at(:day, :amount) }
      (money.keys | sold.keys | owed.keys).sort.filter_map do |day|
        lines = lines(Figures.of(money.fetch(day, [])), sold.fetch(day, []), owed.fetch(day, 0))
        raise DoesNotBalance, "#{day} is off by #{lines.sum { it[:amount] }}" unless lines.sum { it[:amount] }.zero?

        { day:, lines: } unless lines.empty?
      end
    end

    private

    def earned(row)
      account = KINDS.fetch(row[:kind]) { row[:refunded] ? "REFUNDS" : "SALES" }
      { [account, ""] => row[:amount] - row[:tax], ["TAX", row[:tax_name].to_s] => row[:tax] }
    end

    def lines(figures, sold, owed)
      fees = figures[:payout_fees]
      found = Hash.new(0).update(
        ["BALANCE", ""] => figures[:kept] - fees, ["FEES", ""] => figures[:fees] + fees, ["REWARDS", ""] => figures[:rewards],
        ["DISPUTES", ""] => figures[:disputes], ["GIFT_CARDS", ""] => figures[:prepaid], ["OTHER", ""] => -figures[:other]
      )
      sold.each { |row| earned(row).each { |account, amount| found[account] -= amount } }
      # A deal is worth more than it cost. What it gives away is a cost on the day
      # it is sold, and not on the day it is spent.
      given = owed + found[["GIFT_CARDS", ""]]
      found[["GIFT_CARDS", ""]] -= given
      found[["REWARDS", ""]] += given
      found.reject { |_, amount| amount.zero? }.sort_by { |(account, name), _| [Books::ACCOUNTS.index(account), name] }
           .map { |(account, name), amount| { account:, name:, amount: } }
    end
  end
end
