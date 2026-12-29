# frozen_string_literal: true

module Types
  # What joining a plan now would mean for whoever is asking.
  class SubscriptionOfferType < BaseObject
    graphql_name "SubscriptionOffer"

    field :plan, SubscriptionPlanType, null: false
    field :merchant_name, String, null: false
    field :joinable, Boolean, null: false
    field :trial, Boolean, null: false, description: "Whether it starts with free days; each buyer gets them once per shop"
    field :due_today, MoneyType, null: false, description: "Send it back as dueTodayMinor"
    field :first_charge_at, GraphQL::Types::ISO8601DateTime, null: false
    field :next_charge_at, GraphQL::Types::ISO8601DateTime, null: false, description: "The first charge after today"
    field :subscription_id, ID, description: "The one the signed-in buyer already has"

    def first_charge_at = Time.at(object.first_charge_at.seconds).utc
    def next_charge_at = Time.at(object.next_charge_at.seconds).utc
    def subscription_id = object.subscription_id.presence
  end
end
