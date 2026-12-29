# frozen_string_literal: true

require "json"
require "securerandom"

# What a shop sells, at its till and in its online store: one list, so a price
# or a count changed in one place is right in both.
module Catalog
  PRODUCTS = Sequel[:orders][:till_items]
  # Every shop sells in this currency until merchants have one of their own.
  CURRENCY = "USD"
  MAX_PRODUCTS = 200
  MAX_NAME = 60
  MAX_CATEGORY = 40
  MAX_DESCRIPTION = 280
  MAX_PRICE = 1_000_000
  # Control characters can reorder or hide text, and customers read these names.
  HIDDEN = /[\p{Cc}\p{Bidi_Control}]/

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end
  # A product or a choice that is no longer sold, or not the way it was asked for.
  class Gone < StandardError; end
  # Fewer left than asked for. name is the product's.
  class SoldOut < StandardError; end

  module_function

  # Creates a product, or changes the one with this id. fields may hold
  # description, category, options, online, photo_id and tax_rate_id; what is
  # not given stays as it is. count is {count:, seen:}, see Stock.count!. Returns the row.
  def save(db, merchant_id:, name:, price:, id: nil, count: nil, **fields)
    values = { name: name!(name), price: price!(price), **Fields.check!(db, merchant_id, fields) }
    raise InvalidRequest, "name is required" if values[:name].empty?

    Jwallet::Shared::Db.transaction(db) do
      row = id ? change(db, merchant_id, id, values) : add(db, merchant_id, values)
      row = Stock.count!(db, merchant_id:, id: row[:id], **count) if count
      parse(row)
    end
  end

  # See Stock.count!. Returns the row.
  def count(db, merchant_id:, id:, count:, seen: nil) = parse(Stock.count!(db, merchant_id:, id:, count:, seen:))

  # Takes a product off sale. Past sales keep its name and price.
  def archive(db, merchant_id:, id:)
    parse(change(db, merchant_id, id, { archived_at: Sequel::CURRENT_TIMESTAMP }))
  end

  # In the order they were added.
  def on_sale(db, merchant_id) = rows(db, merchant_id).order(:created_at, :id).map { parse(it) }

  # What the online store offers.
  def online(db, merchant_id) = rows(db, merchant_id).where(online: true).order(:created_at, :id).map { parse(it) }

  # Products still on sale, by id.
  def by_id(db, merchant_id, ids) = rows(db, merchant_id).where(id: ids).as_hash(:id).transform_values { parse(it) }

  # Tidied, and possibly empty.
  def name!(text, max: MAX_NAME, what: "name")
    name = text.to_s.gsub(HIDDEN, " ").squeeze(" ").strip
    raise InvalidRequest, "#{what} must be at most #{max} characters" if name.length > max

    name
  end

  def price!(price)
    return price if price.is_a?(Integer) && price.between?(1, MAX_PRICE)

    raise InvalidRequest, "price must be between 1 and #{MAX_PRICE}"
  end

  def rows(db, merchant_id) = db[PRODUCTS].where(merchant_id:, archived_at: nil)

  def add(db, merchant_id, values)
    Merchants.find!(db, merchant_id)
    raise InvalidRequest, "a shop has at most #{MAX_PRODUCTS} products" if rows(db, merchant_id).count >= MAX_PRODUCTS

    db[PRODUCTS].returning.insert(id: SecureRandom.uuid, merchant_id:, currency: CURRENCY, **values).first
  end

  # Another merchant's product is reported as missing.
  def change(db, merchant_id, id, values)
    known = [merchant_id, id].all? { Jwallet::Shared::Ids.uuid?(it) }
    row = rows(db, merchant_id).where(id:).returning.update(values).first if known
    row or raise NotFound, "item #{id} not found"
  end

  def parse(row)
    options = row[:options]
    row.merge(options: options.is_a?(String) ? JSON.parse(options) : options.to_a.map(&:to_h))
  end
  private_class_method :rows, :add, :change, :parse
end
