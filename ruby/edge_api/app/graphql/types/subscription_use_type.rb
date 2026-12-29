# frozen_string_literal: true

module Types
  # One of what a plan includes, handed over.
  class SubscriptionUseType < BaseObject
    graphql_name "SubscriptionUse"

    field :id, ID, null: false
    field :number, String, null: false, description: "Four digits that the shop sees too"
    field :used_at, GraphQL::Types::ISO8601DateTime, null: false
    field :undone, Boolean, null: false, description: "The shop gave it back"

    def used_at = Time.at(object.used_at.seconds).utc
    def undone = !object.undone_at.nil?
  end
end
