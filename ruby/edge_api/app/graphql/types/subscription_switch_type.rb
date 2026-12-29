# frozen_string_literal: true

module Types
  # Another plan the buyer can move to, backed by a Jwallet::Core::V1::SubscriptionSwitch.
  class SubscriptionSwitchType < BaseObject
    graphql_name "SubscriptionSwitch"

    # What moving today would mean.
    class NowType < BaseObject
      graphql_name "SubscriptionSwitchNow"

      field :due_today, MoneyType, null: false, description: "Send it back as dueTodayMinor"
      field :credit, MoneyType, null: false, description: "Already taken off dueToday, for what is paid for and not used"
      field :next_charge_at, GraphQL::Types::ISO8601DateTime, null: false

      def next_charge_at = Time.at(object.next_charge_at.seconds).utc
    end

    field :plan, SubscriptionPlanType, null: false
    field :now, NowType, description: "Null when what is paid for is worth more than this plan, so it can only begin later"
    field :later_at, GraphQL::Types::ISO8601DateTime, null: false, description: "When it begins after using up what is paid for"

    def later_at = Time.at(object.later_at.seconds).utc
  end
end
