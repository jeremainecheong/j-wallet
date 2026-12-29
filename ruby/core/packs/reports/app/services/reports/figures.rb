# frozen_string_literal: true

module Reports
  # Rows of reports.hours as a shop reads them. Costs are positive here, and
  # kept is what is left: sales less every cost.
  module Figures
    ZERO = { orders: 0, sales: 0, refunds: 0, rewards: 0, fees: 0, disputes: 0, prepaid: 0, other: 0, kept: 0, payouts: 0,
             payout_fees: 0 }.freeze

    module_function

    # rows are sums by type: {type:, orders:, gross:, fee:, reward:, prepaid:, net:}.
    def of(rows)
      by = rows.group_by { it[:type] }
      sum = ->(types, name) { by.values_at(*types).compact.flatten.sum { it[name] } }
      shop = by.keys - ["payout"]
      {
        orders: sum.call(%w[payment], :orders), sales: sum.call(%w[payment], :gross),
        refunds: -sum.call(%w[refund refund_failed], :gross), rewards: -sum.call(shop, :reward), fees: -sum.call(shop, :fee),
        disputes: -sum.call(%w[dispute dispute_fee], :gross),
        prepaid: -sum.call(shop, :prepaid), other: sum.call(%w[other], :gross),
        kept: sum.call(shop, :net), payouts: -sum.call(%w[payout], :net),
        payout_fees: -sum.call(%w[payout], :fee)
      }
    end

    # {key => figures}, the largest sales first.
    def by_key(rows)
      rows.group_by { it[:key] }.map { |key, own| { key:, **of(own) } }.sort_by { [-it[:sales], it[:key]] }
    end

    # One for each key, in their order, with zeros where nothing happened.
    def series(rows, keys)
      found = rows.group_by { it[:key] }
      keys.map { |key| { key:, **(found.key?(key) ? of(found[key]) : ZERO) } }
    end

    # kinds are rows of reports.items by kind and tax rate.
    def parts(kinds)
      left = ->(name, only = nil) { kinds.sum { only.nil? || it[:kind] == only ? it[name] : 0 } }
      { tax: left.call(:tax), tips: left.call(:amount, "TIP"), shipping: left.call(:amount, "SHIPPING") }
    end

    # By rate, the largest tax first and what had none last. A gift card is
    # taxed when it is spent, so selling one is not among the sales here.
    def taxes(kinds)
      rates = kinds.reject { it[:kind] == "GIFT_CARD" }.group_by { it.values_at(:tax_name, :tax_ppm) }
      rates = rates.map do |(name, ppm), rows|
        back, sold = rows.partition { it[:refunded] }
        { name: name.to_s, percent_ppm: ppm.to_i, sales: sold.sum { it[:amount] }, tax: sold.sum { it[:tax] },
          refunds: -back.sum { it[:amount] }, tax_refunded: -back.sum { it[:tax] } }
      end
      rates.sort_by { [it[:name].empty? ? 1 : 0, -it[:tax], it[:name], it[:percent_ppm]] }
    end
  end
end
