# frozen_string_literal: true

require "json"

module Till
  # What was bought: [{"name", "price", "quantity"}], fixed when the sale is
  # rung up, so a later price change does not rewrite it.
  module Lines
    UNNAMED = "Counter sale"

    module_function

    # Prices always come from the shop's own list; only an amount typed by
    # hand is taken from the till.
    def price(db, merchant_id, lines)
      raise InvalidRequest, "a sale needs 1 to #{Sales::MAX_LINES} lines" unless lines.size.between?(1, Sales::MAX_LINES)

      items = Till.on_sale(db, merchant_id).where(id: lines.filter_map { item_id(it) }).as_hash(:id)
      lines.map do |line|
        unless line[:quantity].between?(1, Sales::MAX_QUANTITY)
          raise InvalidRequest, "quantity must be between 1 and #{Sales::MAX_QUANTITY}"
        end

        { "quantity" => line[:quantity], **(item_id(line) ? listed(items, line) : typed(line)) }
      end
    end

    def total(lines) = lines.sum { it["price"] * it["quantity"] }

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

    def item_id(line)
      id = line[:item_id].to_s
      return if id.empty?

      Jwallet::Shared::Ids.uuid?(id) ? id : raise(InvalidRequest, "item #{id} not found")
    end

    def listed(items, line)
      item = items[item_id(line)] or raise SaleClosed.new("an item is no longer on this till", code: "till_item_gone")
      { "name" => item[:name], "price" => item[:price] }
    end

    def typed(line)
      name = Till.name!(line[:name])
      { "name" => name.empty? ? UNNAMED : name, "price" => Till.price!(line[:price]) }
    end
    private_class_method :item_id, :listed, :typed
  end
end
