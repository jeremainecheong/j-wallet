# frozen_string_literal: true

module Catalog
  # What somebody is buying, priced from the shop's own list and then fixed, so
  # a later price change does not rewrite it:
  # [{"item", "name", "detail", "price", "quantity"}], detail being the choices.
  module Lines
    MAX_QUANTITY = 99

    module_function

    # lines are {item_id:, choices: [ids], quantity:}. Raises Gone when one is
    # not sold any more, or not that way, and SoldOut when there are too few.
    # products may be given when they were just read.
    def price(db, merchant_id, lines, products: nil)
      ids = lines.map { id!(it[:item_id]) }
      products ||= Catalog.by_id(db, merchant_id, ids)
      priced = lines.map { line(products[it[:item_id]], it) }
      in_stock!(products, priced)
      priced
    end

    def total(lines) = lines.sum { it["price"] * it["quantity"] }

    # {product id => how many}, over all the lines that are products.
    def stock(lines) = lines.select { it["item"] }.group_by { it["item"] }.transform_values { |own| own.sum { it["quantity"] } }

    def quantity!(quantity)
      return quantity if quantity.is_a?(Integer) && quantity.between?(1, MAX_QUANTITY)

      raise InvalidRequest, "quantity must be between 1 and #{MAX_QUANTITY}"
    end

    def line(product, asked)
      quantity = quantity!(asked[:quantity])
      raise Gone, "an item is no longer sold" unless product

      chosen = Options.pick!(product, asked[:choices].to_a)
      { "item" => product[:id], "name" => product[:name], "detail" => chosen.map { it["name"] }.join(", "),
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

    def id!(id) = Jwallet::Shared::Ids.uuid?(id) ? id : raise(InvalidRequest, "item #{id} not found")
    private_class_method :line, :in_stock!, :id!
  end
end
