# frozen_string_literal: true

module Types
  # A shop that sells gift cards. Backed by a Jwallet::Core::V1::GiftSeller message.
  class GiftShopType < BaseObject
    graphql_name "GiftShop"

    field :merchant_name, String, null: false
    field :least, MoneyType, null: false
    field :most, MoneyType, null: false

    def least = Checkout.money(object.least_minor, object.currency)
    def most = Checkout.money(object.most_minor, object.currency)
  end
end
