# frozen_string_literal: true

require "json"

module Catalog
  # Checks what a shop typed about a product, beyond its name and price.
  module Fields
    module_function

    def check!(db, merchant_id, given)
      tax = given[:tax_rate_id]
      fields = given.except(:tax_rate_id).compact.to_h do |field, value|
        [field, case field
                when :description then Catalog.name!(value, max: MAX_DESCRIPTION, what: "description")
                when :category then Catalog.name!(value, max: MAX_CATEGORY, what: "category")
                when :options then Sequel.cast(JSON.generate(Options.check!(value)), :jsonb)
                when :online then value ? true : false
                when :photo_id then photo!(db, merchant_id, value)
                else raise ArgumentError, "unknown field #{field}"
                end]
      end
      tax ? fields.merge(tax!(db, merchant_id, tax)) : fields
    end

    # One of the shop's rates, Tax::UNTAXED, or empty for its default.
    def tax!(db, merchant_id, id)
      return { tax_rate_id: nil, untaxed: id == Tax::UNTAXED } if ["", Tax::UNTAXED].include?(id)

      { tax_rate_id: Tax.find!(db, merchant_id, id)[:id], untaxed: false }
    end

    # Empty takes the photo away.
    def photo!(db, merchant_id, id)
      return if id.empty?
      return id if Photos.owned?(db, merchant_id:, id:)

      raise InvalidRequest, "photo #{id} not found"
    end
    private_class_method :photo!, :tax!
  end
end
