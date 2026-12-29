# frozen_string_literal: true

module Types
  # One person's part of what the buyer asked for.
  class MoneyAskShareType < BaseObject
    graphql_name "MoneyAskShare"

    field :amount, MoneyType, null: false
    field :email, String, null: false
    field :expires_at, GraphQL::Types::ISO8601DateTime, null: false
    field :id, ID, null: false
    field :remind_from, GraphQL::Types::ISO8601DateTime, description: "When a reminder may be sent; null when none can"
    field :reminders, Integer, null: false, description: "Reminders sent so far"
    field :resolved_at, GraphQL::Types::ISO8601DateTime, description: "When it was paid, declined or closed"
    field :status, MoneyRequestStatusEnum, null: false

    def expires_at = time(object.expires_at)
    def remind_from = time(object.remind_from)
    def resolved_at = time(object.resolved_at)

    private

    def time(stamp) = stamp && Time.at(stamp.seconds).utc
  end
end
