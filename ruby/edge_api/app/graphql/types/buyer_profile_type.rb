# frozen_string_literal: true

module Types
  # What the buyer told J-Wallet about themselves.
  class BuyerProfileType < BaseObject
    graphql_name "BuyerProfile"

    field :first_name, String, null: false
    field :last_name, String, null: false
    field :country, String, null: false, description: "ISO 3166-1 alpha-2"
  end
end
