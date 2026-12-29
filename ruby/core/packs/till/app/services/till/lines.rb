# frozen_string_literal: true

require "json"

module Till
  # What was bought: Catalog::Lines, and amounts typed by hand, which have only
  # a name, a price and a quantity.
  module Lines
    UNNAMED = "Counter sale"

    module_function

    # Prices always come from the shop's own list; only an amount typed by
    # hand is taken from the till.
    def price(db, merchant_id, lines)
      raise InvalidRequest, "a sale needs 1 to #{Sales::MAX_LINES} lines" unless lines.size.between?(1, Sales::MAX_LINES)

      items, typed = lines.partition { item?(it) }
      listed = Catalog::Lines.price(db, merchant_id, items).each
      typed = typed.map { typed(it) }.each
      lines.map { item?(it) ? listed.next : typed.next }
    rescue Catalog::Gone => e
      raise SaleClosed.new(e.message, code: "till_item_gone")
    rescue Catalog::SoldOut => e
      raise SaleClosed.new(e.message, code: "till_sold_out")
    end

    def total(lines) = Catalog::Lines.total(lines)

    # The sale row with its lines as Ruby values.
    def parse(sale)
      lines = sale[:lines]
      sale.merge(lines: lines.is_a?(String) ? JSON.parse(lines) : lines.to_a.map(&:to_h))
    end

    # "2 Oat flat white, Cardamom bun": what the order, receipts and the customer's history call it.
    def summary(lines)
      text = lines.map { it["quantity"] == 1 ? it["name"] : "#{it['quantity']} #{it['name']}" }.join(", ")
      text.length > Sales::MAX_REFERENCE ? "#{text[0, Sales::MAX_REFERENCE - 3].rstrip}..." : text
    end

    def item?(line) = !line[:item_id].to_s.empty?

    def typed(line)
      name = Catalog.name!(line[:name])
      { "name" => name.empty? ? UNNAMED : name, "price" => Catalog.price!(line[:price]),
        "quantity" => Catalog::Lines.quantity!(line[:quantity]) }
    end
    private_class_method :item?, :typed
  end
end
