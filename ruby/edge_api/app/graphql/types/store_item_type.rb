# frozen_string_literal: true

module Types
  # Something an online store sells. Backed by {item: TillItem, tax: TaxSettings}.
  class StoreItemType < BaseObject
    graphql_name "StoreItem"

    field :id, ID, null: false
    field :name, String, null: false
    field :description, String, null: false
    field :category, String, null: false, description: "The heading it stands under; empty for none"
    field :price, MoneyType, null: false, description: "Before options"
    field :photo_id, ID, description: "The picture is at /photos/<id>"
    field :stock, Integer, description: "How many are left; null when the shop does not count them"
    field :options, [StoreOptionType], null: false
    field :tax_rate, StoreTaxRateType, description: "Null when it is not taxed"

    delegate :id, :name, :description, :category, :price, to: :item

    def options = item.options.to_a
    def photo_id = item.photo_id.presence
    def stock = item.has_stock? ? item.stock : nil

    def tax_rate
      return if item.tax_rate_id == "none"

      rates = object[:tax].rates
      rates.find { it.id == item.tax_rate_id } || rates.find { it.id == object[:tax].default_rate_id }
    end

    private

    def item = object[:item]
  end
end
