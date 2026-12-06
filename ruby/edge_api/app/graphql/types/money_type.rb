# frozen_string_literal: true

module Types
  # Integer minor units (cents for USD) as a BigInt, which serializes as a
  # string so int64 amounts survive JavaScript.
  class MoneyType < BaseObject
    description "An amount in integer minor units, never a float"

    field :amount_minor, GraphQL::Types::BigInt, null: false
    field :currency, String, null: false, description: "ISO 4217 code, for example USD"
  end
end
