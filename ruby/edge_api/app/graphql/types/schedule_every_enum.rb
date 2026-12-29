# frozen_string_literal: true

module Types
  # How often a planned payment happens.
  class ScheduleEveryEnum < BaseEnum
    graphql_name "ScheduleEvery"

    value "ONCE"
    value "WEEK"
    value "FORTNIGHT", "Every two weeks"
    value "MONTH", "On the same day of each month, or its last day when it is shorter"
  end
end
