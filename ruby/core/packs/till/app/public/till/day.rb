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

    # Returns the totals; people is keyed by who rang the sales up (nil for an API key).
    def summary(db, merchant_id:, from:, to:)
      raise InvalidRequest, "the day must be at most #{LONGEST / 3600} hours" unless (to - from).between?(1, LONGEST)

      Merchants.find!(db, merchant_id)
      sales = paid(db, merchant_id, from, to)
      money = Payments.totals_by_method(db, sales.map { it[:order_id] })
      {
        sales: sales.size, taken: sales.sum { it[:amount] }, tips: sales.sum { tip(it) },
        refunded: refunded(db, merchant_id, from, to), fees: money.sum { it[:fees] },
        from_balance: money.sum { it[:method] == "WALLET" ? it[:amount] : 0 },
        from_card: money.sum { it[:method] == "CARD" ? it[:amount] : 0 },
        hours: hours(sales, from, to), items: items(sales), people: people(sales)
      }
    end

    def paid(db, merchant_id, from, to)
      rows = db[SALES.as(:s)].join(Orders::TABLE.as(:o), id: Sequel[:s][:order_id])
                             .where(Sequel[:s][:merchant_id] => merchant_id, Sequel[:o][:status] => "COMPLETED")
                             .where { (s[:created_at] >= from - LOOK_BACK) & (s[:created_at] < to) }
                             .where { (o[:completed_at] >= from) & (o[:completed_at] < to) }
                             .select(Sequel[:s][:lines], :subtotal, :taken_by, :order_id, Sequel[:o][:amount], :completed_at)
      rows.map { Lines.parse(it) }
    end

    # Refunds given that day, whenever the sale was: money that left the shop today.
    def refunded(db, merchant_id, from, to)
      db[Refunds::TABLE.as(:r)].join(SALES.as(:s), order_id: Sequel[:r][:order_id])
                               .where(Sequel[:s][:merchant_id] => merchant_id, Sequel[:r][:status] => %w[PENDING SUCCEEDED])
                               .where { (r[:created_at] >= from) & (r[:created_at] < to) }
                               .sum(Sequel[:r][:amount]).to_i
    end

    def hours(sales, from, to)
      totals = Array.new(((to - from) / 3600.0).ceil, 0)
      sales.each { totals[((it[:completed_at] - from) / 3600).floor] += it[:amount] }
      totals
    end

    def items(sales)
      sold = sales.flat_map { it[:lines] }.group_by { it["name"] }.map do |name, lines|
        { name:, quantity: lines.sum { it["quantity"] }, amount: Lines.total(lines) }
      end
      sold.sort_by { [-it[:amount], it[:name]] }.first(BEST_SELLERS)
    end

    def people(sales)
      people = sales.group_by { it[:taken_by] }.map do |id, own|
        { id:, sales: own.size, amount: own.sum { it[:amount] }, tips: own.sum { tip(it) } }
      end
      people.sort_by { -it[:amount] }
    end

    def tip(sale) = sale[:amount] - sale[:subtotal]
    private_class_method :paid, :refunded, :hours, :items, :people, :tip
  end
end
