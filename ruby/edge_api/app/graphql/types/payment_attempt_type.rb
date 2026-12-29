# frozen_string_literal: true

module Types
  # A card payment attempt, backed by a Jwallet::Core::V1::CardPaymentAttempt.
  # Poll it until it leaves PENDING/UNKNOWN; finish 3-D Secure with
  # clientSecret in Stripe.js while it is REQUIRES_ACTION.
  class PaymentAttemptType < BaseObject
    graphql_name "PaymentAttempt"

    field :id, ID, null: false, method: :attempt_id
    field :order_id, ID, description: "Null for a wallet top-up"
    field :status, CardPaymentStatusEnum, null: false
    field :amount, MoneyType, null: false
    field :reward, MoneyType, description: "What the shop's reward covers besides amount; null when it is not used"
    field :client_secret, String, description: "Set while REQUIRES_ACTION"
    field :failure_message, String

    def client_secret = object.status == :CARD_PAYMENT_STATUS_REQUIRES_ACTION ? object.client_secret.presence : nil
    def failure_message = object.failure_message.presence

    def reward
      return unless object.reward_minor.positive?

      Jwallet::Core::V1::Money.new(amount_minor: object.reward_minor,
                                   currency: object.amount.currency)
    end

    def order_id = object.order_id.presence
  end
end
