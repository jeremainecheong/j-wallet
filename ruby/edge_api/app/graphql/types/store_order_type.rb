# frozen_string_literal: true

module Types
  # An order placed ahead, for whoever has its address. Backed by a
  # Jwallet::Core::V1::StoreOrder.
  class StoreOrderType < BaseObject
    graphql_name "StoreOrder"

    field :code, String, null: false
    field :number, String, null: false, description: "What staff call out, such as K47"
    field :state, StoreOrderStateEnum, null: false
    field :merchant_name, String, null: false
    field :store_slug, String, description: "Null when the store is closed for good"
    field :customer, String, null: false
    field :note, String, null: false
    field :lines, [TillLineType], null: false, description: "At the shop's own prices"
    field :total, MoneyType, null: false, description: "Tax included"
    field :discount, OrderDiscountType, description: "The code on it, already taken off total"
    field :refunded, MoneyType, null: false
    field :taxes, [TaxAmountType], null: false, description: "The tax inside the total, by rate"
    field :tax_added, Boolean, null: false, description: "Whether the tax came on top of the prices of the lines"
    field :tax_number, String
    field :asap, Boolean, null: false
    field :ready_by, GraphQL::Types::ISO8601DateTime, null: false
    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :paid_at, GraphQL::Types::ISO8601DateTime
    field :started_at, GraphQL::Types::ISO8601DateTime
    field :ready_at, GraphQL::Types::ISO8601DateTime
    field :closed_at, GraphQL::Types::ISO8601DateTime, description: "When it was picked up or cancelled"
    field :cancelled_by, String, description: "SHOP or CUSTOMER"
    field :order_id, ID, null: false, description: "The order to pay"
    field :address, String, null: false
    field :pickup_note, String, null: false
    field :time_zone, String, null: false

    %i[ready_by created_at paid_at started_at ready_at closed_at].each do |name|
      define_method(name) { object.public_send(name)&.then { Time.at(it.seconds) } }
    end

    def lines = object.lines.to_a
    def taxes = TaxAmountType.of(object.taxes, object.total.currency)
    def discount = object.discount && { code: object.discount_code, amount: object.discount }
    def store_slug = object.store_slug.presence
    def tax_number = object.tax_number.presence
    def cancelled_by = object.cancelled_by.presence
  end
end
