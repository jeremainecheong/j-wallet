# frozen_string_literal: true

module Mutations
  # What pays for a subscription from now on. An overdue payment is tried again at once.
  class SetSubscriptionPayment < SubscriptionMutation
    description "Choose what pays for a subscription from now on"

    argument :id, ID, required: true
    argument :pay_with, Types::SubscriptionPayWithEnum, required: true
    argument :saved_payment_method_id, ID,
             required: false, description: "Required for CARD. For WALLET, the card that steps in when the balance is too low"

    def resolve(id:, pay_with:, saved_payment_method_id: nil)
      buyer_id = buyer_id!
      answering do
        service.set_subscription_payment(
          V1::SetSubscriptionPaymentRequest.new(id:, buyer_id:, pay_with:, card_id: saved_payment_method_id.to_s),
          deadline: core_deadline
        )
      end
    end
  end
end
