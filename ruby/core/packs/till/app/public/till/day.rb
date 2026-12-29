# frozen_string_literal: true

module Till
  # A day at the till, added up from its paid sales. The shop's clock decides
  # when the day starts, so the caller says. What a reward covered is money the
  # shop gave away, so it counts as rewards and not as taken.
  module Day
    LONGEST = 26 * 3600 # a day the clocks go back is 25 hours
    # A sale counts on the day it was paid. It is rung up at most this long before.
    LOOK_BACK = 86_400
    BEST_SELLERS = 10

    module_function

    # Returns the totals; people are who stood at the till: a staff_id, or without one the
    # account it was signed in with (taken_by).
    def summary(db, merchant_id:, from:, to:)
      raise InvalidRequest, "the day must be at most #{LONGEST / 3600} hours" unless (to - from).between?(1, LONGEST)

      Merchants.find!(db, merchant_id)
      sales = paid(db, merchant_id, from, to)
      money = Payments.totals_by_method(db, sales.map { it[:order_id] })
      rewards = sales.sum { it[:reward] }
      {
        sales: sales.size, taken: sales.sum { paid_for(it) }, rewards:, tips: sales.sum { tip(it) },
        discounts: sales.sum { it[:discount_amount] },
        refunded: refunded(db, merchant_id, from, to), fees: money.sum { it[:fees] },
        from_balance: money.sum { it[:method] == "WALLET" ? it[:amount] : 0 } - rewards,
        from_card: money.sum { it[:method] == "CARD" ? it[:amount] : 0 },
        hours: hours(sales, from, to), items: items(sales), people: people(sales)
      }
    end

    # Sales paid in that time, as :s joined to their orders as :o.
    def paid_between(db, merchant_id, from, to)
      db[SALES.as(:s)].join(Orders::TABLE.as(:o), id: Sequel[:s][:order_id])
                      .where(Sequel[:s][:merchant_id] => merchant_id, Sequel[:o][:status] => "COMPLETED")
                      .where { (s[:created_at] >= from - LOOK_BACK) & (s[:created_at] < to) }
                      .where { (o[:completed_at] >= from) & (o[:completed_at] < to) }
    end

    def paid(db, merchant_id, from, to)
      rows = paid_between(db, merchant_id, from, to)
      with_rewards(db, rows.select(Sequel[:s][:lines], :subtotal, :taken_by, :staff_id, :order_id, Sequel[:o][:amount],
                                   :discount_amount, :completed_at))
    end

    # :reward is the part of the sale a reward covered.
    def with_rewards(db, sales)
      rewards = Rewards.by_order(db, sales.map { it[:order_id] })
      sales.map { Lines.parse(it).merge(reward: rewards.dig(it[:order_id], :used).to_i) }
    end

    # Refunds given that day, whenever the sale was: money that left the shop
    # today. A reward that was given back is not money.
    def refunded(db, merchant_id, from, to)
      db[Refunds::TABLE.as(:r)].join(SALES.as(:s), order_id: Sequel[:r][:order_id])
                               .where(Sequel[:s][:merchant_id] => merchant_id, Sequel[:r][:status] => %w[PENDING SUCCEEDED])
                               .where { (r[:created_at] >= from) & (r[:created_at] < to) }
                               .sum(Sequel[:r][:amount] - Sequel[:r][:reward_amount]).to_i
    end

    def hours(sales, from, to)
      totals = Array.new(((to - from) / 3600.0).ceil, 0)
      sales.each { totals[((it[:completed_at] - from) / 3600).floor] += paid_for(it) }
      totals
    end

    def items(sales)
      sold = sales.flat_map { it[:lines] }.group_by { it["name"] }.map do |name, lines|
        { name:, quantity: lines.sum { it["quantity"] }, amount: Catalog::Lines.total(lines) }
      end
      sold.sort_by { [-it[:amount], it[:name]] }.first(BEST_SELLERS)
    end

    def people(sales)
      people = sales.group_by { it[:staff_id] ? { staff_id: it[:staff_id] } : { taken_by: it[:taken_by] } }.map do |who, own|
        { **who, sales: own.size, amount: own.sum { paid_for(it) }, tips: own.sum { tip(it) } }
      end
      people.sort_by { -it[:amount] }
    end

    def tip(sale) = sale[:amount] + sale[:discount_amount] - sale[:subtotal]
    def paid_for(sale) = sale[:amount] - sale[:reward]
    private_class_method :paid, :with_rewards, :refunded, :hours, :items, :people, :tip, :paid_for
  end
end
