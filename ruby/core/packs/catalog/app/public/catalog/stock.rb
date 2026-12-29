# frozen_string_literal: true

module Catalog
  # How many are left. An order takes its products out in the transaction that
  # starts its payment and puts them back if that payment falls through, always
  # after locking the order and in product order, so the till and the store
  # never sell the same last one twice. Products nobody counts are not touched.
  module Stock
    HELD = Sequel[:orders][:order_stock]
    MAX = 1_000_000

    module_function

    # Notes what a new order will take: {product id => how many}.
    def plan(db, order_id, quantities)
      db[HELD].multi_insert(quantities.map { |product_id, quantity| { order_id:, product_id:, quantity: } })
    end

    # A payment for this locked order is starting.
    def take!(db, order_id)
      Jwallet::Shared::Db.require_transaction!(db)
      held(db, order_id, taken: false).each do |row|
        id, quantity = row.values_at(:product_id, :quantity)
        next mark(db, row, true) if db[PRODUCTS].where(id:).where { stock >= quantity }
                                                .update(stock: Sequel[:stock] - quantity) == 1

        name = db[PRODUCTS].where(id:).exclude(stock: nil).get(:name)
        raise SoldOut, "#{name} is sold out" if name
      end
    end

    # The payment that took them fell through, or the shop cancelled the order.
    def give_back!(db, order_id)
      Jwallet::Shared::Db.require_transaction!(db)
      held(db, order_id, taken: true).each do |row|
        db[PRODUCTS].where(id: row[:product_id]).exclude(stock: nil).update(stock: Sequel[:stock] + row[:quantity])
        mark(db, row, false)
      end
    end

    # Someone counted: count is what they typed, nil to stop counting, and seen
    # what their screen showed. Only the difference is applied, so what was
    # sold meanwhile stays sold. Returns the row.
    def count!(db, merchant_id:, id:, count:, seen: nil)
      raise InvalidRequest, "stock must be between 0 and #{MAX}" unless count.nil? || count.between?(0, MAX)

      stock = seen && count ? Sequel.lit("least(greatest(coalesce(stock + ?, ?), 0), ?)", count - seen, count, MAX) : count
      known = [merchant_id, id].all? { Jwallet::Shared::Ids.uuid?(it) }
      row = db[PRODUCTS].where(id:, merchant_id:, archived_at: nil).returning.update(stock:).first if known
      row or raise NotFound, "item #{id} not found"
    end

    def held(db, order_id, taken:) = db[HELD].where(order_id:, taken:).order(:product_id).all
    def mark(db, row, taken) = db[HELD].where(row.slice(:order_id, :product_id)).update(taken:)
    private_class_method :held, :mark
  end
end
