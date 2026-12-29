# frozen_string_literal: true

module Types
  # What a shop sells that renews by itself, as a buyer sees it.
  class SubscriptionPlanType < BaseObject
    graphql_name "SubscriptionPlan"

    field :id, ID, null: false
    field :code, String, null: false, description: "The last part of its address, /join/<code>"
    field :name, String, null: false
    field :description, String
    field :price, MoneyType, null: false, description: "For one period"
    field :period_unit, SubscriptionPeriodEnum, null: false
    field :period_count, Int, null: false, description: "How many units one period is"
    field :trial_days, Int, null: false

    field :includes, String, description: "What people get to use, in the singular, such as coffee; null for nothing"
    field :includes_count, Int, null: false
    field :includes_every, PlanEveryEnum

    def includes = object.includes.presence
    def includes_every = object.includes_every.presence

    def description = object.description.presence
  end
end
