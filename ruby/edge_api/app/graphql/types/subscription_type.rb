# frozen_string_literal: true

module Types
  # One of the buyer's subscriptions, backed by a Jwallet::Core::V1::Subscription.
  class SubscriptionType < BaseObject
    graphql_name "Subscription"

    TIMES = { period_end: "What is paid for, or free, runs until then",
              created_at: "When the buyer joined",
              resumes_at: "When a pause is over; null when it waits for the buyer",
              canceled_at: "When it ended",
              next_try_at: "When an overdue payment is tried again; null when it waits for the buyer",
              more_at: "When there is more of what the plan includes; null when there is not",
              retry_until: "When it ends if an overdue payment is not made" }.freeze

    field :id, ID, null: false
    field :plan, SubscriptionPlanType, null: false
    field :next_plan, SubscriptionPlanType, description: "The plan that begins at periodEnd, when the buyer is moving to one"
    field :merchant_name, String, null: false
    field :status, SubscriptionStatusEnum, null: false
    field :pay_with, SubscriptionPayWithEnum, null: false
    field :card_id, ID, description: "The saved card that pays, or that steps in when the balance is too low"
    field :ends, Boolean, null: false, description: "Ends at periodEnd"
    field :pauses, Boolean, null: false, description: "Pauses at periodEnd"
    field :stopped_by, SubscriptionStoppedByEnum, description: "Who ended or paused it"
    field :cancel_reason, String
    field :failure_code, String, description: "Why an overdue payment did not go through"
    field :payment_under_way, Boolean, null: false
    field :uses_left, Int, null: false, description: "Of what the plan includes, for now"
    TIMES.each do |name, about|
      field(name, GraphQL::Types::ISO8601DateTime, null: !%i[period_end created_at].include?(name), description: about)
      define_method(name) { object.public_send(name)&.then { Time.at(it.seconds).utc } }
    end

    %i[card_id stopped_by cancel_reason failure_code].each { |name| define_method(name) { object.public_send(name).presence } }
  end
end
