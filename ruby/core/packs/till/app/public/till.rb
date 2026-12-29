# frozen_string_literal: true

require "securerandom"

# The till: a shop takes payment at the counter. Staff tap items or type an
# amount (Till::Sales), the customer scans the sale's code and pays an ordinary
# order from their phone. Here: the shop's items and whether it takes tips.
module Till
  ITEMS = Sequel[:orders][:till_items]
  SETTINGS = Sequel[:orders][:till_settings]
  SALES = Sequel[:orders][:till_sales]
  # Every till charges in this currency until merchants have one of their own.
  CURRENCY = "USD"
  MAX_ITEMS = 200
  MAX_NAME = 60
  MAX_PRICE = 1_000_000
  # Control characters can reorder or hide text, and customers read these names.
  HIDDEN = /[\p{Cc}\p{Bidi_Control}]/

  class NotFound < StandardError; end
  class InvalidRequest < StandardError; end

  # The sale is past the point where this can be done to it. code says why.
  class SaleClosed < StandardError
    attr_reader :code

    def initialize(message, code:)
      super(message)
      @code = code
    end
  end

  module_function

  # What the till screen starts with: {merchant_name:, tips:, items: [rows],
  # tax: Tax.settings}.
  def open(db, merchant_id:)
    merchant = Merchants.find!(db, merchant_id)
    { merchant_name: merchant[:name].to_s, tips: tips?(db, merchant[:id]), items: on_sale(db, merchant[:id]).all,
      tax: Tax.settings(db, merchant_id: merchant[:id]) }
  end

  def tips?(db, merchant_id) = db[SETTINGS].where(merchant_id:).get(:tips) || false

  def set_tips(db, merchant_id:, tips:)
    Merchants.find!(db, merchant_id)
    db[SETTINGS].insert_conflict(target: :merchant_id, update: { tips: }).insert(merchant_id:, tips:)
  end

  # Creates an item, or changes the one with this id. tax_rate_id is one of
  # the shop's rates, Tax::UNTAXED, or nil for its default. Returns the row.
  def save_item(db, merchant_id:, name:, price:, id: nil, tax_rate_id: nil)
    values = { name: name!(name), price: price!(price), **tax_of!(db, merchant_id, tax_rate_id) }
    raise InvalidRequest, "name is required" if values[:name].empty?

    return change_item(db, merchant_id, id, values) if id

    Jwallet::Shared::Db.transaction(db) do
      Merchants.find!(db, merchant_id)
      raise InvalidRequest, "a till holds at most #{MAX_ITEMS} items" if on_sale(db, merchant_id).count >= MAX_ITEMS

      db[ITEMS].returning.insert(id: SecureRandom.uuid, merchant_id:, currency: CURRENCY, **values).first
    end
  end

  # Takes an item off the till. Past sales keep its name and price.
  def archive_item(db, merchant_id:, id:)
    change_item(db, merchant_id, id, { archived_at: Sequel::CURRENT_TIMESTAMP })
  end

  def on_sale(db, merchant_id) = db[ITEMS].where(merchant_id:, archived_at: nil).order(:created_at, :id)

  # Tidied, and possibly empty.
  def name!(text)
    name = text.to_s.gsub(HIDDEN, " ").squeeze(" ").strip
    raise InvalidRequest, "name must be at most #{MAX_NAME} characters" if name.length > MAX_NAME

    name
  end

  def price!(price)
    return price if price.is_a?(Integer) && price.between?(1, MAX_PRICE)

    raise InvalidRequest, "price must be between 1 and #{MAX_PRICE}"
  end

  def tax_of!(db, merchant_id, tax_rate_id)
    return { tax_rate_id: nil, untaxed: tax_rate_id == Tax::UNTAXED } if [nil, Tax::UNTAXED].include?(tax_rate_id)

    { tax_rate_id: Tax.find!(db, merchant_id, tax_rate_id)[:id], untaxed: false }
  end

  # Another merchant's item is reported as missing.
  def change_item(db, merchant_id, id, values)
    known = [merchant_id, id].all? { Jwallet::Shared::Ids.uuid?(it) }
    row = on_sale(db, merchant_id).unordered.where(id:).returning.update(values).first if known
    row or raise NotFound, "item #{id} not found"
  end
  private_class_method :change_item, :tax_of!
end
