# frozen_string_literal: true

require "json"

module Till
  # What was bought: Catalog::Lines, and amounts typed by hand, which have no
  # "item_id" and are taxed at the shop's default rate.
  module Lines
    UNNAMED = "Counter sale"

    module_function

    # Prices always come from the shop's own list; only an amount typed by
    # hand is taken from the till.
    def price(db, merchant, lines)
      raise InvalidRequest, "a sale needs 1 to #{Sales::MAX_LINES} lines" unless lines.size.between?(1, Sales::MAX_LINES)

      Catalog::Lines.price(db, merchant, lines.map { it[:item_id].to_s.empty? ? typed(it) : it })
    rescue Catalog::Gone => e
      raise SaleClosed.new(e.message, code: "till_item_gone")
    rescue Catalog::SoldOut => e
      raise SaleClosed.new(e.message, code: "till_sold_out")
    end

    # The order's lines.
    def for_order(lines, tip)
      sold = Catalog::Lines.for_order(lines)
      tip.positive? ? [*sold, { kind: "TIP", name: "Tip", quantity: 1, amount: tip, tax: 0 }] : sold
    end

    # The sale row with its lines as Ruby values.
    def parse(sale)
      lines = sale[:lines]
      sale.merge(lines: lines.is_a?(String) ? JSON.parse(lines) : lines.to_a.map(&:to_h))
    end

    def typed(line)
      name = Catalog.name!(line[:name])
      { "name" => name.empty? ? UNNAMED : name, "price" => Catalog.price!(line[:price]),
        "quantity" => Catalog::Lines.quantity!(line[:quantity]) }
    end
    private_class_method :typed
  end
end
