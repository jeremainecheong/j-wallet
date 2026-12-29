# frozen_string_literal: true

module Mutations
  # The buyer adds money from a linked bank account. Core records the top-up;
  # PaymentWorkflow asks the bank. Poll Query.topup: usableNow is set as soon
  # as Stripe accepts the payment, the rest arrives days later.
  class TopUpFromBank < BankMutation
    description "Add money to the wallet from a linked bank account"

    argument :bank_account_id, ID, required: true
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "In cents, at least 100"
    argument :idempotency_key, String, required: true, description: "One per top-up; reuse it to retry"

    field :topup, Types::TopupType
    field :errors, [Types::UserErrorType], null: false

    def resolve(bank_account_id:, amount_minor:, idempotency_key:)
      guarded(topup: nil) do
        started = core.bank_topups.start_bank_topup(
          Jwallet::Core::V1::StartBankTopupRequest.new(
            idempotency: Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{buyer_id!}", key: idempotency_key),
            wallet_id:, bank_account_id:, amount: Jwallet::Core::V1::Money.new(amount_minor:, currency: "USD")
          ), deadline: core_deadline
        )
        context.fetch(:workflows).start(started.card_attempt)
        { topup: started.topup, errors: [] }
      end
    end
  end
end
