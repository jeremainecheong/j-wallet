# frozen_string_literal: true

module Mutations
  # The buyer ends or pauses a subscription, or takes that back.
  class ChangeSubscription < SubscriptionMutation
    description "End or pause a subscription, or take that back. Repeating it changes nothing more"

    argument :id, ID, required: true
    argument :change, Types::SubscriptionChangeEnum, required: true
    argument :months, Int, required: false, default_value: 0,
                           description: "For PAUSE: 1 to 3, or 0 to wait until the buyer starts it again"

    def resolve(id:, change:, months:)
      buyer_id = buyer_id!
      return refused_with(:INVALID, "A pause lasts 1 to 3 months") unless months.between?(0, 3)

      answering do
        service.change_subscription(V1::ChangeSubscriptionRequest.new(id:, buyer_id:, change:, months:), deadline: core_deadline)
      end
    end
  end
end
