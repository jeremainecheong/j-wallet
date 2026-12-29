# frozen_string_literal: true

require "json"
require "securerandom"

module Till
  # Sales at the counter. A sale is paid when its order is COMPLETED and never
  # for any other reason, so what the till shows cannot run ahead of the money.
  #
  # The order is made when the customer presses Pay, with their tip in it. If
  # they change their mind about the tip, the unpaid order is voided and
  # replaced under a lock on the sale, so only one order can ever be paid.
  # Locks go sale, then order; paying locks the order alone.
  module Sales
    # Long enough to find a phone, short enough that nobody pays for a sale the shop has forgotten.
    TTL = 15 * 60
    MAX_LINES = 60
    MAX_TOTAL = 1_000_000
    MIN_TOTAL = 50 # the least a card can be charged
    # A tip may match the sale, or reach this on a small one. More is a slipped finger.
    GENEROUS_TIP = 2_000
    CLOSED = {
      "PAID" => "this sale is already paid", "PAYING" => "a payment for this sale is under way",
      "CANCELLED" => "this sale was cancelled", "EXPIRED" => "this sale was not paid in time"
    }.freeze

    # What with_orders adds to a sale from its order, till and location.
    JOINED = {
      %i[o status] => :order_status, %i[o amount] => :order_amount, %i[o discount_amount] => :order_discount,
      %i[o discount_code] => :discount_code, %i[o prepaid_amount] => :prepaid, %i[o completed_at] => :paid_at,
      %i[r name] => :register_name, %i[l name] => :location_name, %i[l address] => :location_address,
      %i[r location_id] => :till_location_id, %i[o location_id] => :location_id
    }.freeze

    module_function

    # Rings up a sale once per idempotency key. lines are {item_id:, quantity:}
    # with choices:, or {name:, price:, quantity:}; subtotal is what the till
    # showed, with any tax the shop adds to its prices. at says where
    # (Till::Place). Returns the sale's id.
    def create(db, actor:, key:, merchant_id:, lines:, subtotal:, taken_by: nil, at: {})
      Jwallet::Shared::Db.transaction(db) do
        params = { merchant_id:, lines:, subtotal:, taken_by: }
        Idempotency.run(db, actor:, operation: "till.sale", key:, params:) do
          merchant = Merchants.lock_payable!(db, merchant_id)
          register, person = Place.staffed!(db, merchant_id:, **at)
          priced = Lines.price(db, merchant, lines)
          check_subtotal!(priced, subtotal)
          { "id" => insert(db, merchant_id:, taken_by:, lines: priced, subtotal:,
                               register_id: register&.fetch(:id), staff_id: person&.fetch(:id)) }
        end
      end.fetch("id")
    end

    # One merchant's own sale, with what is known of its payment. Another
    # merchant's is reported as missing, and so is one made outside the
    # locations within.
    def find!(db, merchant_id:, id:, within: nil)
      row = with_orders(db).where(Sequel[:s][:id] => id, Sequel[:s][:merchant_id] => merchant_id).first if uuids?(id, merchant_id)
      row = nil if within && row && !within.include?(row[:location_id] || row[:till_location_id])
      raise NotFound, "sale #{id} not found" unless row

      with_payments(db, [row]).first
    end

    # Paid sales, newest first. Returns [rows, has_more].
    def list(db, merchant_id:, limit: 20, starting_after: nil, within: nil)
      limit = 20 if limit.to_i.zero?
      raise InvalidRequest, "limit must be between 1 and 100" unless limit.between?(1, 100)

      scope = with_orders(db).where(Sequel[:s][:merchant_id] => Merchants.find!(db, merchant_id)[:id],
                                    Sequel[:o][:status] => "COMPLETED")
      scope = scope.where(Sequel[:o][:location_id] => within) if within
      unless starting_after.to_s.empty?
        cursor = find!(db, merchant_id:, id: starting_after)
        scope = scope.where(Sequel.lit("(s.created_at, s.id) < (?, ?)", cursor[:created_at], cursor[:id]))
      end
      rows = scope.reverse(Sequel[:s][:created_at], Sequel[:s][:id]).limit(limit + 1).all
      [with_payments(db, rows.first(limit)), rows.length > limit]
    end

    # What a customer who scanned the code sees. The first look tells the till
    # that somebody is there.
    def resolve(db, code:)
      row = with_orders(db).where(code: code.to_s.downcase).first or raise NotFound, "sale #{code} not found"
      if status(row) == "WAITING"
        db[SALES].where(id: row[:id], opened_at: nil).update(opened_at: Sequel::CURRENT_TIMESTAMP)
        row[:opened_at] = Time.now
      end
      with_payments(db, [row]).first
    end

    # What the shop's rewards offer this buyer (nil before sign-in) on a sale,
    # or nil. A reward covers what is left after a discount code, never the tip.
    def reward(db, code:, buyer_id: nil)
      sale = with_orders(db).where(code: code.to_s.downcase).first or raise NotFound, "sale #{code} not found"
      sold = sale[:subtotal] - sale[:order_discount].to_i
      Rewards.for_purchase(db, buyer_id:, amount: sold, **sale.slice(:merchant_id, :currency))
    end

    # Whose sale it is, and its currency.
    def shop(db, code:)
      db[SALES].where(code: code.to_s.downcase).select(:merchant_id, :currency, :order_id).first or
        raise NotFound, "sale #{code} not found"
    end

    # The customer decided to pay total, tip included: the order to pay.
    # Asking again gives the same order, so it needs no key. total is the price
    # before a discount code; a code on the order stays when the tip changes.
    def open_order(db, code:, tip:, total:)
      Jwallet::Shared::Db.transaction(db) do
        sale = lock!(db, code: code.to_s.downcase)
        check_total!(sale, tip, total)
        closed!(sale) unless %w[WAITING OPENED].include?(status(sale))
        next Orders.find!(db, sale[:order_id]) if sale[:order_id] && gross(sale) == total

        before = sale[:order_id] && Orders.find!(db, sale[:order_id])
        Orders.void!(db, sale[:order_id], reason: "amount_changed") if before
        order = Discounts.carry_over!(db, from: before, to: new_order(db, sale, tip, total))
        order = Prepaid.carry_over!(db, from: before, to: order)
        db[SALES].where(id: sale[:id]).update(order_id: order[:id])
        order
      end
    end

    # Makes sure nobody can pay it any more. Refused once it is paid, or while
    # a card is being charged: that payment has to finish either way first.
    def cancel(db, merchant_id:, id:, within: nil)
      find!(db, merchant_id:, id:, within:)
      Jwallet::Shared::Db.transaction(db) do
        sale = lock!(db, id:, merchant_id:)
        closed!(sale) if %w[PAID PAYING].include?(status(sale))
        next if sale[:cancelled_at]

        Orders.void!(db, sale[:order_id], reason: "sale_cancelled") if sale[:order_id]
        db[SALES].where(id:).update(cancelled_at: Sequel::CURRENT_TIMESTAMP)
      end
      find!(db, merchant_id:, id:)
    end

    # The order's own status decides; only an unpaid sale can be cancelled or run out.
    def status(sale)
      return "PAID" if sale[:order_status] == "COMPLETED"
      return "PAYING" if sale[:order_status] == "APPROVED"
      return "CANCELLED" if sale[:cancelled_at]
      return "EXPIRED" if sale[:expires_at] <= Time.now

      sale[:opened_at] ? "OPENED" : "WAITING"
    end

    # The tax in what is sold, after any discount, as Tax.summary, and whether it came on top of the shop's prices.
    def taxes(sale) = Catalog::Lines.taxes(sale[:lines], off: sale[:order_discount].to_i)
    def tax_added?(sale) = Catalog::Lines.tax_added?(sale[:lines])

    # nil until there is an order.
    def tip(sale) = sale[:order_amount] && (gross(sale) - sale[:subtotal])

    # What the order would cost without its discount code.
    def gross(sale) = sale[:order_amount] + sale[:order_discount]

    def new_order(db, sale, tip, total)
      amount = Jwallet::Shared::Money.new(amount_minor: total, currency: sale[:currency])
      Orders.create_within(db, merchant_id: sale[:merchant_id], intent: "CAPTURE", amount:,
                               merchant_reference: Catalog::Lines.summary(sale[:lines]), pay_before: sale[:expires_at],
                               location_id: Registers.location(db, sale[:register_id]),
                               lines: Lines.for_order(sale[:lines], tip),
                               stock: Catalog::Lines.stock(sale[:lines]), tip:)
    end

    def insert(db, **values)
      id = SecureRandom.uuid
      lines = Sequel.cast(JSON.generate(values.fetch(:lines)), :jsonb)
      db[SALES].insert(id:, code: new_code, **values, lines:, currency: CURRENCY,
                       tips: Till.tips?(db, values.fetch(:merchant_id)),
                       share_tips: Staff::Shifts.settings(db, merchant_id: values.fetch(:merchant_id))[:share_tips],
                       confirmation: format("%04d", SecureRandom.random_number(10_000)),
                       expires_at: Sequel.lit("now() + ?::INTERVAL", "#{TTL} seconds"))
      id
    end

    def check_subtotal!(lines, subtotal)
      sum = Catalog::Lines.due(lines)
      raise InvalidRequest, "a sale must be between #{MIN_TOTAL} and #{MAX_TOTAL}" unless sum.between?(MIN_TOTAL, MAX_TOTAL)
      return if sum == subtotal

      raise SaleClosed.new("a price has changed: these items now cost #{sum}, not #{subtotal}", code: "till_price_changed")
    end

    def check_total!(sale, tip, total)
      most = sale[:tips] ? [sale[:subtotal], GENEROUS_TIP].max : 0
      raise InvalidRequest, "tip must be between 0 and #{most}" unless tip.between?(0, most)
      return if total == sale[:subtotal] + tip

      raise InvalidRequest, "total must be #{sale[:subtotal] + tip}, the sale and the tip"
    end

    # The sale and its order's state, both held until commit.
    def lock!(db, **which)
      sale = db[SALES].where(**which).for_update.first or raise NotFound, "sale not found"
      order = sale[:order_id] ? Orders.lock!(db, sale[:order_id]) : {}
      Lines.parse(sale).merge(order_status: order[:status], order_amount: order[:amount],
                              order_discount: order[:discount_amount])
    end

    def closed!(sale)
      state = status(sale)
      raise SaleClosed.new(CLOSED.fetch(state), code: "till_sale_#{state.downcase}")
    end

    def with_orders(db)
      db[SALES.as(:s)].left_join(Orders::TABLE.as(:o), id: Sequel[:s][:order_id])
                      .left_join(Registers::TABLE.as(:r), id: Sequel[:s][:register_id])
                      .left_join(Locations::TABLE.as(:l), id: Sequel[:r][:location_id])
                      .select(Sequel[:s].*, *JOINED.map { |(table, column), name| Sequel[table][column].as(name) })
    end

    # Adds :paid_with, :refunded and :reward (see Rewards.by_order) to the paid ones.
    def with_payments(db, rows)
      paid = rows.select { status(it) == "PAID" }.map { it[:order_id] }
      methods = Payments.methods_by_order(db, paid)
      refunded = Refunds.totals_by_order(db, paid)
      rewards = Rewards.by_order(db, paid)
      rows.map do |row|
        id = row[:order_id]
        Lines.parse(row).merge(paid_with: paid_with(methods[id]), refunded: refunded.fetch(id, 0), reward: rewards[id])
      end
    end

    # How what prepaid money did not cover was paid, or PREPAID when that was all of it.
    def paid_with(methods)
      return if methods.nil?

      methods -= ["PREPAID"] if methods.size > 1
      methods.size > 1 ? "SPLIT" : { "WALLET" => "BALANCE" }.fetch(methods.first, methods.first)
    end

    def new_code = Array.new(PaymentLinks::CODE_LENGTH) { PaymentLinks::CODE_ALPHABET.sample(random: SecureRandom) }.join
    def uuids?(*ids) = ids.all? { Jwallet::Shared::Ids.uuid?(it) }
    private_class_method :new_order, :insert, :check_subtotal!, :check_total!, :lock!, :closed!, :with_orders, :with_payments,
                         :paid_with, :new_code, :uuids?
  end
end
