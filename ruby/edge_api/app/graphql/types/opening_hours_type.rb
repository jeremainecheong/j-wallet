# frozen_string_literal: true

module Types
  # One stretch a store is open on a weekday.
  class OpeningHoursType < BaseObject
    graphql_name "OpeningHours"

    field :day, String, null: false, description: "mon, tue, wed, thu, fri, sat or sun"
    field :opens, Integer, null: false, description: "Minutes after midnight, on the shop's clock"
    field :closes, Integer, null: false
  end
end
