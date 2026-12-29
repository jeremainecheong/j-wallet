# frozen_string_literal: true

module Types
  class PlanEveryEnum < BaseEnum
    graphql_name "PlanEvery"

    value "DAY", "A day at the shop, from midnight"
    value "PERIOD", "What one payment pays for"
  end
end
