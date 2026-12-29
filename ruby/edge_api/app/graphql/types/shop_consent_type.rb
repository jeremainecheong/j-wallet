# frozen_string_literal: true

module Types
  # What a buyer agreed to with one shop. Backed by a Jwallet::Core::V1::ShopConsent message.
  class ShopConsentType < BaseObject
    graphql_name "ShopConsent"

    field :merchant_id, ID, null: false
    field :merchant_name, String
    field :asked, Boolean, null: false, description: "The buyer answered before, either way; do not ask again"
    field :can_agree, Boolean, null: false, description: "False for sandbox guests, who have no address to share"
    field :shared, Boolean, null: false, description: "The shop sees the buyer's first name and email"
    field :messages, Boolean, null: false, description: "The shop may write to the buyer, at most once a week"
    field :last_message_at, GraphQL::Types::ISO8601DateTime

    def merchant_name = object.merchant_name.presence
    def last_message_at = object.last_message_at && Time.at(object.last_message_at.seconds).utc
  end
end
