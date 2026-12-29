# frozen_string_literal: true

module Types
  class SubscriptionSwitchWhenEnum < BaseEnum
    graphql_name "SubscriptionSwitchWhen"

    value "NOW", "A new period starts today; dueToday is charged"
    value "PERIOD_END", "When what is paid for is over; nothing is charged today"
  end
end
