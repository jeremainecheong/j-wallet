# frozen_string_literal: true

module Types
  # A passkey the buyer made on one of their devices.
  class PasskeyType < BaseObject
    graphql_name "Passkey"

    field :id, ID, null: false
    field :name, String, null: false, description: "The device it was made on"
    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :last_used_at, GraphQL::Types::ISO8601DateTime

    def created_at = Time.at(object.created_at_unix).utc
    def last_used_at = object.last_used_at_unix.zero? ? nil : Time.at(object.last_used_at_unix).utc
  end
end
