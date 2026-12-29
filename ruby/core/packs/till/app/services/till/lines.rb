# frozen_string_literal: true

require "json"

module Till
  # What was bought: [{"name", "price", "quantity", "item_id"}], fixed when the
  # sale is rung up, so a later price change does not rewrite it. Where tax
  # applies a line also has "due", what the customer pays for it, and "tax",
  # "tax_rate_id", "tax_name" and "tax_ppm", the tax inside that.
  module Lines
    UNNAMED = "Counter sale"

    module_function

    # Prices always come from the shop's own list; only an amount typed by
    # hand is taken from the till.
    def price(db, merchant, lines)
      raise InvalidRequest, "a sale needs 1 to #{Sales::MAX_LINES} lines" unless lines.size.between?(1, Sales::MAX_LINES)

      items = Till.on_sale(db, merchant[:id]).where(id: lines.filter_map { item_id(it) }).as_hash(:id)
      priced = lines.map do |line|
        unless line[:quantity].between?(1, Sales::MAX_QUANTITY)
          raise InvalidRequest, "quantity must be between 1 and #{Sales::MAX_QUANTITY}"
        end

        { "quantity" => line[:quantity], **(item_id(line) ? listed(items, line) : typed(line)) }
      end
      taxed(db, merchant, priced, items)
    end

    # At the shop's own prices.
    def total(lines) = lines.sum { it["price"] * it["quantity"] }

    # What the customer pays before a tip.
    def due(lines) = lines.sum { due_for(it) }

    # [{name:, percent_ppm:, amount:}] and whether it came on top of the prices.
    # off is what a discount took off them.
    def taxes(lines, off: 0) = Tax.summary(Tax.scale(for_order(lines, 0), amount: due(lines) - off))
    def tax_added?(lines) = due(lines) > total(lines)

    # The order's lines.
    def for_order(lines, tip)
      sold = lines.map do |line|
        { kind: "SALE", name: line["name"], quantity: line["quantity"], amount: due_for(line), product_id: line["item_id"],
          tax: line["tax"].to_i, tax_rate_id: line["tax_rate_id"], tax_name: line["tax_name"], tax_ppm: line["tax_ppm"] }
      end
      tip.positive? ? [*sold, { kind: "TIP", name: "Tip", quantity: 1, amount: tip, tax: 0 }] : sold
    end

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
      { "name" => item[:name], "price" => item[:price], "item_id" => item[:id] }
    end

    def typed(line)
      name = Till.name!(line[:name])
      { "name" => name.empty? ? UNNAMED : name, "price" => Till.price!(line[:price]) }
    end

    def due_for(line) = line["due"] || (line["price"] * line["quantity"])

    def taxed(db, merchant, lines, items)
      asked = lines.map do |line|
        item = items[line["item_id"]].to_h
        { name: line["name"], quantity: line["quantity"], amount: line["price"] * line["quantity"],
          tax_rate_id: item[:untaxed] ? Tax::UNTAXED : item[:tax_rate_id] }
      end
      lines.zip(Tax.quote(db, merchant:, lines: asked)[:lines]).map do |line, quoted|
        next line unless quoted[:tax_name]

        line.merge("due" => quoted[:amount], **quoted.slice(:tax, :tax_rate_id, :tax_name, :tax_ppm).transform_keys(&:to_s))
      end
    end
    private_class_method :item_id, :listed, :typed, :due_for, :taxed
  end
end
