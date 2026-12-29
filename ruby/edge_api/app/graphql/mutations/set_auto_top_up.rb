# frozen_string_literal: true

module Mutations
  # Turns automatic top-ups on, or changes them.
  class SetAutoTopUp < BankMutation
    description "Add money by itself whenever the balance runs low"

    argument :bank_account_id, ID, required: false
    argument :card_id, ID, required: false, description: "A saved card, instead of a bank account"
    argument :threshold_minor, GraphQL::Types::BigInt, required: true, description: "Top up when the balance is below this"
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "How much to add each time"
    argument :monthly_cap_minor, GraphQL::Types::BigInt, required: true, description: "The most to add in any 30 days"

    field :auto_top_up, Types::AutoTopUpType
    field :errors, [Types::UserErrorType], null: false

    def resolve(**rule)
      guarded(auto_top_up: nil) do
        request = Jwallet::Core::V1::SetAutoTopupRequest.new(wallet_id:, **rule)
        { auto_top_up: core.bank_topups.set_auto_topup(request, deadline: core_deadline).auto_topup, errors: [] }
      end
    end
  end
end
