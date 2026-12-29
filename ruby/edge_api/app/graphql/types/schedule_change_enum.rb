# frozen_string_literal: true

module Types
  # What can be done to a planned payment.
  class ScheduleChangeEnum < BaseEnum
    graphql_name "ScheduleChange"

    value "PAUSE"
    value "RESUME", "Goes on from the next date; what was missed is not made up for"
    value "SKIP", "Leaves out one date"
    value "STOP", "For good"
  end
end
