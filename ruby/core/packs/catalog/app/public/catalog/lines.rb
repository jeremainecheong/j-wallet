# frozen_string_literal: true

module Catalog
  # What somebody is buying, priced from the shop's own list and then fixed, so
  # a later price change does not rewrite it:
  # [{"item_id", "name", "detail", "price", "quantity"}], detail being the
  # choices. Where tax applies a line also has "due", what the customer pays for
  # it, and "tax", "tax_rate_id", "tax_name" and "tax_ppm", the tax inside that.
  module Lines
    MAX_QUANTITY = 99
    MAX_SUMMARY = 80

    module_function

    # lines are {item_id:, choices: [ids], quantity:}, or lines with a price
    # already on them (string keys), which are only taxed. Raises Gone when a
    # product is not sold any more, or not that way, and SoldOut when there are
    # too few. merchant is the merchant's row. online_only counts what the
    # online store does not offer as gone.
    def price(db, merchant, lines, online_only: false)
      ids = lines.filter_map { id!(it[:item_id]) if it.key?(:item_id) }
      products = Catalog.by_id(db, merchant[:id], ids)
      products.select! { |_, product| product[:online] } if online_only
      priced = lines.map { it.key?(:item_id) ? line(products[it[:item_id]], it) : it }
      in_stock!(products, priced)
      taxed(db, merchant, priced, products)
    end

    # At the shop's own prices.
    def total(lines) = lines.sum { it["price"] * it["quantity"] }

    # What the customer pays, tax included.
    def due(lines) = lines.sum { due_for(it) }

    # [{name:, percent_ppm:, amount:}] and whether it came on top of the prices.
    # off is what a discount took off them.
    def taxes(lines, off: 0) = Tax.summary(Tax.scale(for_order(lines), amount: due(lines) - off))
    def tax_added?(lines) = due(lines) > total(lines)

    # The order's lines (Orders.create_within).
    def for_order(lines)
      lines.map do |line|
        { kind: "SALE", name: line["name"], detail: line["detail"], quantity: line["quantity"], amount: due_for(line),
          product_id: line["item_id"], tax: line["tax"].to_i, tax_rate_id: line["tax_rate_id"], tax_name: line["tax_name"],
          tax_ppm: line["tax_ppm"] }
      end
    end

    # {product id => how many}, over all the lines that are products.
    def stock(lines)
      lines.select { it["item_id"] }.group_by { it["item_id"] }.transform_values { |own| own.sum { it["quantity"] } }
    end

    # "2 Oat flat white, Cardamom bun": what the order, receipts and the customer's history call it.
    def summary(lines)
      text = lines.map { it["quantity"] == 1 ? it["name"] : "#{it['quantity']} #{it['name']}" }.join(", ")
      text.length > MAX_SUMMARY ? "#{text[0, MAX_SUMMARY - 3].rstrip}..." : text
    end

    def quantity!(quantity)
      return quantity if quantity.is_a?(Integer) && quantity.between?(1, MAX_QUANTITY)

      raise InvalidRequest, "quantity must be between 1 and #{MAX_QUANTITY}"
    end

    def line(product, asked)
      quantity = quantity!(asked[:quantity])
      raise Gone, "an item is no longer sold" unless product

      chosen = Options.pick!(product, asked[:choices].to_a)
      { "item_id" => product[:id], "name" => product[:name], "detail" => chosen.map { it["name"] }.join(", "),
        "price" => product[:price] + chosen.sum { it["price"] }, "quantity" => quantity }
        .reject { |key, value| key == "detail" && value.empty? }
    end

    def in_stock!(products, lines)
      stock(lines).each do |id, wanted|
        left = products[id][:stock]
        next if left.nil? || left >= wanted

        name = products[id][:name]
        raise SoldOut, left.zero? ? "#{name} is sold out" : "only #{left} left of #{name}"
      end
    end

    def taxed(db, merchant, lines, products)
      asked = lines.map do |line|
        product = products[line["item_id"]].to_h
        { name: line["name"], quantity: line["quantity"], amount: line["price"] * line["quantity"],
          tax_rate_id: product[:untaxed] ? Tax::UNTAXED : product[:tax_rate_id] }
      end
      lines.zip(Tax.quote(db, merchant:, lines: asked)[:lines]).map do |line, quoted|
        next line unless quoted[:tax_name]

        line.merge("due" => quoted[:amount], **quoted.slice(:tax, :tax_rate_id, :tax_name, :tax_ppm).transform_keys(&:to_s))
      end
    end

    def due_for(line) = line["due"] || (line["price"] * line["quantity"])
    def id!(id) = Jwallet::Shared::Ids.uuid?(id) ? id : raise(InvalidRequest, "item #{id} not found")
    private_class_method :line, :in_stock!, :taxed, :due_for, :id!
  end
end
