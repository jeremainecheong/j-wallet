# frozen_string_literal: true

module Types
  class SubscriptionChangeEnum < BaseEnum
    graphql_name "SubscriptionChange"

    value "CANCEL", "End it when what is paid for runs out; at once when overdue or paused", value: :SUBSCRIPTION_CHANGE_CANCEL
    value "PAUSE", "Stop charging when what is paid for runs out, for some months", value: :SUBSCRIPTION_CHANGE_PAUSE
    value "KEEP", "Take back an end or a pause that has not happened yet", value: :SUBSCRIPTION_CHANGE_KEEP
  end
end
