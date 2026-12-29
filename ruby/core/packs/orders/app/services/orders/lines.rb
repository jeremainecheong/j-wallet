# frozen_string_literal: true

module Orders
  # What an order is for. Written once, with the order, and never changed.
  module Lines
    COLUMNS = %i[kind name detail product_id quantity amount tax tax_rate_id tax_name tax_ppm].freeze
    MAX = 200

    module_function

    def add!(db, order, lines)
      return if lines.empty?
      raise InvalidRequest, "an order has at most #{MAX} lines" if lines.size > MAX

      sum = lines.sum { it[:amount] }
      raise InvalidRequest, "the lines add up to #{sum}, not the order's #{order[:amount]}" unless sum == order[:amount]

      whose = { order_id: order[:id], merchant_id: order[:merchant_id] }
      db[LINES].multi_insert(lines.map.with_index do |line, position|
        { **whose, position:, **COLUMNS.to_h do |name|
          [name, line[name]]
        end }
      end)
    end

    # An order made with an amount alone. The amount is what the customer
    # pays, so any tax is inside it. Payment links and subscriptions
    # name what they sell, so their orders have a line even without tax.
    def for_amount(db, merchant, order)
      kind = order[:payment_link_id] || order[:subscription_charge_id] ? "SALE" : "AMOUNT"
      return [] if kind == "AMOUNT" && merchant[:tax_rate_id].nil?

      line = { kind:, name: order[:merchant_reference], quantity: 1, amount: order[:amount] }
      Tax.quote(db, merchant:, lines: [line], inclusive: true)[:lines]
    end
  end
end
