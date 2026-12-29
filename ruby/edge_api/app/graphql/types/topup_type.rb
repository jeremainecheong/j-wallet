# frozen_string_literal: true

module Types
  # A card or bank top-up of the buyer's wallet, backed by a Jwallet::Core::V1::Topup.
  class TopupType < BaseObject
    graphql_name "Topup"

    field :id, ID, null: false
    field :wallet_id, ID, null: false
    field :amount, MoneyType, null: false
    field :status, TopupStatusEnum, null: false
    field :payment_attempt, PaymentAttemptType, null: false,
                                                description: "The card payment behind the top-up; finish 3-D Secure here"

    field :created_at, GraphQL::Types::ISO8601DateTime, null: false
    field :bank_name, String, description: "The bank it comes from; null for a card"
    field :bank_last4, String
    field :usable_now, MoneyType, null: false, description: "What the wallet has of it already"
    field :arrives_on, GraphQL::Types::ISO8601Date, description: "When a bank top-up should have arrived in full"
    field :automatic, Boolean, null: false, method: :auto, description: "Started because the balance ran low"

    def created_at = Time.iso8601(object.created_at)
    def bank_name = object.bank_name.presence
    def bank_last4 = object.bank_last4.presence
    def arrives_on = object.expected_on.presence && Date.iso8601(object.expected_on)

    # Nothing is in the wallet before a card is charged; everything is after.
    def usable_now
      object.status == "SUCCEEDED" ? object.amount : object.advanced
    end

    def payment_attempt
      Checkout.find_attempt(context.fetch(:core), object.payment_attempt_id, deadline: CoreClient.deadline)
    end
  end
end
