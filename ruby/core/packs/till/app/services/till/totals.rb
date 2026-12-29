# frozen_string_literal: true

module Till
  # Adds up paid sales. What a reward covered is money the shop gave away, so
  # it counts as rewards and not as taken. Neither is what a discount code took off.
  module Totals
    BATCH = 1_000
    COLUMNS = [Sequel[:s][:id], Sequel[:s][:lines], :subtotal, :taken_by, :staff_id, :order_id, Sequel[:o][:amount],
               :discount_amount, :completed_at].freeze

    module_function

    # The rows of a dataset of sales (:s) joined to their orders (:o), with
    # :reward, the part of the sale a reward covered.
    def read(db, sales)
      sales.select(*COLUMNS).all.each_slice(BATCH).flat_map do |rows|
        rewards = Rewards.by_order(db, rows.map { it[:order_id] })
        rows.map { Lines.parse(it).merge(reward: rewards.dig(it[:order_id], :used).to_i) }
      end
    end

    def of(db, sales)
      money = sales.each_slice(BATCH).flat_map { |rows| Payments.totals_by_method(db, rows.map { it[:order_id] }) }
      rewards = sales.sum { it[:reward] }
      paid_with = ->(method) { money.sum { it[:method] == method ? it[:amount] : 0 } }
      { sales: sales.size, taken: sales.sum { paid_for(it) }, rewards:, tips: sales.sum { tip(it) },
        discounts: sales.sum { it[:discount_amount] }, fees: money.sum { it[:fees] },
        from_balance: paid_with["WALLET"] - rewards, from_card: paid_with["CARD"],
        from_prepaid: paid_with["PREPAID"] }
    end

    # Who stood at the till, most sold first: a staff_id, or without one the
    # account it was signed in with (taken_by).
    def people(sales)
      people = sales.group_by { it[:staff_id] ? { staff_id: it[:staff_id] } : { taken_by: it[:taken_by] } }.map do |who, own|
        { **who, sales: own.size, amount: own.sum { paid_for(it) }, tips: own.sum { tip(it) } }
      end
      people.sort_by { -it[:amount] }
    end

    # The tax in them by rate, added up from what each sale's own receipt says.
    def taxes(sales)
      each = sales.flat_map { Catalog::Lines.taxes(it[:lines], off: it[:discount_amount]) }
      each.group_by { it.slice(:name, :percent_ppm) }.map { |rate, taxes| { **rate, amount: taxes.sum { it[:amount] } } }
    end

    def tip(sale) = sale[:amount] + sale[:discount_amount] - sale[:subtotal]
    def paid_for(sale) = sale[:amount] - sale[:reward]
  end
end
