# frozen_string_literal: true

module Mutations
  # Turns automatic top-ups off. Money already on its way still arrives.
  class TurnOffAutoTopUp < BankMutation
    description "Stop automatic top-ups"

    field :errors, [Types::UserErrorType], null: false

    def resolve
      guarded do
        core.bank_topups.turn_off_auto_topup(Jwallet::Core::V1::TurnOffAutoTopupRequest.new(wallet_id:), deadline: core_deadline)
        { errors: [] }
      end
    end
  end
end
