# frozen_string_literal: true

module Mutations
  # The buyer gives up on a card payment their bank is asking them about, to
  # start over with something else. Without this it would wait for them a day.
  class StopSubscriptionPayment < SubscriptionMutation
    description "Give up on a card payment that waits for the buyer; follow paymentAttempt until it has ended"

    argument :id, ID, required: true

    def resolve(id:)
      found = Subscriptions.find(core, id:, buyer_id: buyer_id!, deadline: core_deadline)
      return refused_with(*Subscriptions::REFUSALS.fetch("resource_missing")) unless found

      attempt = Subscriptions.attempt(core, found, deadline: core_deadline)
      # Anything further along is with the bank, and will end by itself.
      if attempt&.status == :CARD_PAYMENT_STATUS_REQUIRES_ACTION
        context.fetch(:workflows).signal(attempt, :cancel, { "reason" => "requested_by_customer" })
      end
      { subscription: found.subscription, errors: [] }
    rescue Temporalio::Error => e
      refused(e)
    end
  end
end
