# frozen_string_literal: true

module Types
  # What a customer sees of a sale at the counter, and later its receipt.
  # Backed by a Jwallet::Core::V1::TillSale from ResolveTillSale.
  class TillSaleType < BaseObject
    graphql_name "TillSale"

    field :code, String, null: false
    field :merchant_name, String, null: false
    field :status, TillSaleStatusEnum, null: false
    field :lines, [TillLineType], null: false
    field :subtotal, MoneyType, null: false
    field :tips, Boolean, null: false, description: "Whether the shop takes tips"
    field :tip, MoneyType, description: "Set once the customer pressed Pay"
    field :discount, OrderDiscountType, description: "The code on its order, already taken off total"
    field :total, MoneyType, null: false
    field :confirmation, String, description: "The number to show at the counter; null until it is paid"
    field :order_id, ID, description: "Set once the customer pressed Pay"
    field :expires_at, GraphQL::Types::ISO8601DateTime, null: false
    field :paid_at, GraphQL::Types::ISO8601DateTime
    field :paid_with, String, description: "BALANCE, CARD or SPLIT; null until it is paid"
    field :sold_at, String, description: "The shop's location, as a receipt shows it; null when it has none"
    field :reward, TillSaleRewardType, description: "What the shop's rewards did; null unless they had a part in it"

    def reward = object.reward_used && object
    def sold_at = [object.location_name, object.location_address].compact_blank.join(", ").presence
    def confirmation = object.confirmation.presence
    def discount = object.discount && { code: object.discount_code, amount: object.discount }
    def order_id = object.order_id.presence
    def paid_with = object.paid_with.presence
    def expires_at = Time.at(object.expires_at.seconds)
    def paid_at = object.paid_at && Time.at(object.paid_at.seconds)
  end
end
