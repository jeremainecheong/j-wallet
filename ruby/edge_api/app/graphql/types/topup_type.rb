# frozen_string_literal: true

module Types
  # A card top-up of the buyer's wallet, backed by a Jwallet::Core::V1::Topup.
  class TopupType < BaseObject
    graphql_name "Topup"

    field :id, ID, null: false
    field :wallet_id, ID, null: false
    field :amount, MoneyType, null: false
    field :status, TopupStatusEnum, null: false
    field :payment_attempt, PaymentAttemptType, null: false,
                                                description: "The card payment behind the top-up; finish 3-D Secure here"

    def payment_attempt
      Checkout.find_attempt(context.fetch(:core), object.payment_attempt_id, deadline: CoreClient.deadline)
    end
  end
end
