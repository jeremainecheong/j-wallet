# frozen_string_literal: true

module Till
  # A day at the till, added up from its paid sales. The shop's clock decides
  # when the day starts, so the caller says.
  module Day
    LONGEST = 26 * 3600 # a day the clocks go back is 25 hours
    # A sale counts on the day it was paid. It is rung up at most this long before.
    LOOK_BACK = 86_400
    BEST_SELLERS = 10

    module_function

    # The totals of the whole shop, one till, one location, or the locations within.
    def summary(db, merchant_id:, from:, to:, register_id: nil, location_id: nil, within: nil)
      raise InvalidRequest, "the day must be at most #{LONGEST / 3600} hours" unless (to - from).between?(1, LONGEST)

      Merchants.find!(db, merchant_id)
      place = [[Sequel[:s][:register_id], register_id], [Sequel[:o][:location_id], location_id],
               [Sequel[:o][:location_id], within]].select(&:last)
      sales = Totals.read(db, paid_between(db, merchant_id, from, to).where(place))
      { **Totals.of(db, sales), refunded: refunded(db, merchant_id, from, to, place),
                                hours: hours(sales, from, to), items: items(sales), people: Totals.people(sales) }
    end

    # Sales paid in that time, as :s joined to their orders as :o.
    def paid_between(db, merchant_id, from, to)
      db[SALES.as(:s)].join(Orders::TABLE.as(:o), id: Sequel[:s][:order_id])
                      .where(Sequel[:s][:merchant_id] => merchant_id, Sequel[:o][:status] => "COMPLETED")
                      .where { (s[:created_at] >= from - LOOK_BACK) & (s[:created_at] < to) }
                      .where { (o[:completed_at] >= from) & (o[:completed_at] < to) }
    end

    # Refunds given that day, whenever the sale was: money that left the shop
    # today. A reward that was given back is not money.
    def refunded(db, merchant_id, from, to, place)
      db[Refunds::TABLE.as(:r)].join(SALES.as(:s), order_id: Sequel[:r][:order_id])
                               .join(Orders::TABLE.as(:o), id: Sequel[:s][:order_id]).where(place)
                               .where(Sequel[:s][:merchant_id] => merchant_id, Sequel[:r][:status] => %w[PENDING SUCCEEDED])
                               .where { (r[:created_at] >= from) & (r[:created_at] < to) }
                               .sum(Sequel[:r][:amount] - Sequel[:r][:reward_amount]).to_i
    end

    def hours(sales, from, to)
      totals = Array.new(((to - from) / 3600.0).ceil, 0)
      sales.each { totals[((it[:completed_at] - from) / 3600).floor] += Totals.paid_for(it) }
      totals
    end

    def items(sales)
      sold = sales.flat_map { it[:lines] }.group_by { it["name"] }.map do |name, lines|
        { name:, quantity: lines.sum { it["quantity"] }, amount: Catalog::Lines.total(lines) }
      end
      sold.sort_by { [-it[:amount], it[:name]] }.first(BEST_SELLERS)
    end
    private_class_method :refunded, :hours, :items
  end
end
