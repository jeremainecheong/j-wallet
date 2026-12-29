# frozen_string_literal: true

module Mutations
  # Moves money between the balance and a pot.
  class MovePotMoney < SavingsMutation
    description "Set money aside in a pot, or take it back out"

    argument :id, ID, required: true
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "Integer minor units, e.g. cents"
    argument :out, Boolean, required: false, default_value: false, description: "From the pot back to the balance"
    argument :idempotency_key, String,
             required: true, description: "One per attempt; reuse it when retrying an attempt whose outcome is unknown"

    field :pot, Types::SavingsPotType

    def resolve(id:, amount_minor:, out:, idempotency_key:)
      answering do
        request = Jwallet::Core::V1::MovePotMoneyRequest.new(
          idempotency: idempotency(idempotency_key), wallet_id:, pot_id: id, out:, amount: Wallets.money!(amount_minor, CURRENCY)
        )
        { pot: savings.move_pot_money(request, deadline: core_deadline).pot }
      end
    end
  end
end
