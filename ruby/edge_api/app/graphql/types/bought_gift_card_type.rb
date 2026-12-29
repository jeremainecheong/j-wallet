# frozen_string_literal: true

module Types
  # A gift card as whoever bought it sees it. Backed by a Jwallet::Core::V1::GiftCard message.
  class BoughtGiftCardType < BaseObject
    graphql_name "BoughtGiftCard"

    field :code, String, description: "What opens it; null until it is paid for"
    field :merchant_name, String, null: false
    field :value, MoneyType, null: false
    field :to_name, String, null: false
    field :to_email, String, description: "Where it is sent; null when the buyer passes it on"

    def code = (object.code unless object.status == "WAITING")
    def to_email = object.to_email.presence
  end
end
