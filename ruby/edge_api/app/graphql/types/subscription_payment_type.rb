# frozen_string_literal: true

module Types
  # What a subscription was charged for one period.
  class SubscriptionPaymentType < BaseObject
    graphql_name "SubscriptionPayment"

    field :id, ID, null: false
    field :order_id, ID, null: false
    field :amount, MoneyType, null: false
    field :credit, MoneyType, null: false, description: "Already taken off, for what was not used of the plan before"
    field :plan_name, String, description: "Null on old payments"
    field :paid, Boolean, null: false
    field :at, GraphQL::Types::ISO8601DateTime, null: false, description: "When it was paid, or when it was due"
    field :period_start, GraphQL::Types::ISO8601DateTime, null: false
    field :period_end, GraphQL::Types::ISO8601DateTime, null: false

    def plan_name = object.plan_name.presence
    def paid = object.status == "PAID"
    def at = Time.at((object.paid_at || object.period_start).seconds).utc
    def period_start = Time.at(object.period_start.seconds).utc
    def period_end = Time.at(object.period_end.seconds).utc
  end
end
