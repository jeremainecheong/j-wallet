# frozen_string_literal: true

require "securerandom"

# The till: a shop takes payment at the counter. Staff tap items or type an
# amount (Till::Sales), the customer scans the sale's code and pays an ordinary
# order from their phone. What a shop sells is in the catalog pack. Here:
# whether it takes tips.
module Till
  SETTINGS = Sequel[:orders][:till_settings]
  SALES = Sequel[:orders][:till_sales]
  CURRENCY = Catalog::CURRENCY

  class NotFound < StandardError; end
  InvalidRequest = Catalog::InvalidRequest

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
    { merchant_name: merchant[:name].to_s, tips: tips?(db, merchant[:id]), items: Catalog.on_sale(db, merchant[:id]),
      tax: Tax.settings(db, merchant_id: merchant[:id]) }
  end

  def tips?(db, merchant_id) = db[SETTINGS].where(merchant_id:).get(:tips) || false

  def set_tips(db, merchant_id:, tips:)
    Merchants.find!(db, merchant_id)
    db[SETTINGS].insert_conflict(target: :merchant_id, update: { tips: }).insert(merchant_id:, tips:)
  end
end
