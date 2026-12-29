# frozen_string_literal: true

module Types
  class SubscriptionPeriodEnum < BaseEnum
    graphql_name "SubscriptionPeriod"

    value "WEEK"
    value "MONTH"
    value "YEAR"
  end
end
