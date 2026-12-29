# frozen_string_literal: true

module Types
  # One month of the wallet. Its lines are Wallet.activity from startsAt and before endsAt.
  class StatementMonthType < BaseObject
    graphql_name "StatementMonth"

    field :month, String, null: false, description: "YYYY-MM"
    field :starts_at, GraphQL::Types::ISO8601DateTime, null: false
    field :ends_at, GraphQL::Types::ISO8601DateTime, null: false, description: "The first moment of the next month"
    field :opening, MoneyType, null: false
    field :closing, MoneyType, null: false, description: "The balance now, for the month that is not over"
    field :money_in, MoneyType, null: false
    field :money_out, MoneyType, null: false
    field :saved, MoneyType, null: false, description: "What pots held at the end"

    def starts_at = Time.at(object.starts_at.seconds).utc
    def ends_at = Time.at(object.ends_at.seconds).utc
  end
end
