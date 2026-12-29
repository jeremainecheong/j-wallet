# frozen_string_literal: true

module Types
  # The free pickup times of one day.
  class PickupDayType < BaseObject
    graphql_name "PickupDay"

    field :date, String, null: false, description: "On the shop's calendar, such as 2027-01-31"
    field :times, [GraphQL::Types::ISO8601DateTime], null: false

    def times = object["times"].map { Time.at(it.seconds) }
  end
end
