# frozen_string_literal: true

module Types
  # A gift card as whoever has its code sees it. Backed by a
  # Jwallet::Core::V1::GiftCard message. Once somebody saved it to their wallet
  # the code shows nobody else what is on it.
  class GiftCardType < BaseObject
    graphql_name "GiftCard"

    field :code, String, null: false
    field :merchant_name, String, null: false
    field :value, MoneyType, null: false, description: "What it was worth when it was bought"
    field :left, MoneyType, description: "Null when it is in somebody else's wallet"
    field :state, GiftCardStateEnum, null: false
    field :yours, Boolean, null: false, description: "It is in this buyer's wallet"
    field :from_name, String, null: false
    field :to_name, String, null: false
    field :message, String, null: false

    def left = (money(object.left_minor) unless elsewhere?)
    def value = object.value
    def yours = !object.owner_id.empty? && object.owner_id == context[:buyer_id]
    def from_name = elsewhere? ? "" : object.from_name
    def to_name = elsewhere? ? "" : object.to_name
    def message = elsewhere? ? "" : object.message

    def state
      return "SAVED" if elsewhere?
      return { "FROZEN" => "CHECKING", "CANCELLED" => "CANCELLED" }.fetch(object.status) unless object.status == "ACTIVE"

      object.left_minor.zero? ? "EMPTY" : "READY"
    end

    private

    def elsewhere? = !object.owner_id.empty? && object.owner_id != context[:buyer_id]
    def money(minor) = Checkout.money(minor, object.value.currency)
  end
end
