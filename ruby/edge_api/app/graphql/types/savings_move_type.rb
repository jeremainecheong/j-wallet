# frozen_string_literal: true

module Types
  # One change of a pot's balance.
  class SavingsMoveType < BaseObject
    graphql_name "SavingsMove"

    field :id, ID, null: false
    field :kind, SavingsMoveKindEnum, null: false
    field :amount, MoneyType, null: false, description: "Signed: positive went into the pot"
    field :purchases, Integer, description: "ROUND_UP: how many purchases the change is from"
    field :created_at, GraphQL::Types::ISO8601DateTime, null: false

    def kind = object.kind.to_s.delete_prefix("POT_MOVE_KIND_")
    def purchases = object.purchases.nonzero?
    def created_at = Time.at(object.created_at.seconds, object.created_at.nanos, :nsec).utc
  end
end
