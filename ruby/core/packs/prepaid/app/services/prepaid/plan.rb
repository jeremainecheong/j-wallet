# frozen_string_literal: true

module Prepaid
  # What each credit covers of an order that nobody has started to pay.
  module Plan
    module_function

    # Returns the order's row.
    def write!(db, order, credits)
      db[USES].where(order_id: order[:id]).delete
      shares = split(order[:amount], credits)
      shares.each_with_index do |(credit, amount), position|
        db[USES].insert(order_id: order[:id], credit_id: credit[:id], position:, amount:)
      end
      Orders.set_prepaid!(db, order, shares.sum(&:last))
    end

    # The order's price changed, or a credit on it did.
    def replan!(db, order)
      ids = db[USES].where(order_id: order[:id]).order(:position).select_map(:credit_id)
      found = db[CREDITS].where(id: ids, status: "ACTIVE").as_hash(:id)
      write!(db, order, found.values_at(*ids).compact)
    end

    # [[credit, amount], ...]: each gives what it can until the order is
    # covered, or a card can still be charged for the rest.
    def split(total, credits)
      worth = credits.sum { it[:balance] }
      left = worth >= total ? total : [worth, total - LEAST_LEFT].min
      credits.filter_map do |credit|
        share = [credit[:balance], left].min
        next unless share.positive?

        left -= share
        [credit, share]
      end
    end
    private_class_method :split
  end
end
