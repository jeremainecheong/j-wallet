# frozen_string_literal: true

module Mutations
  # Opens a savings pot.
  class CreatePot < SavingsMutation
    description "Open a savings pot, with a first amount from the balance if there is one"

    argument :name, String, required: true, description: "1 to 40 characters"
    argument :goal_minor, GraphQL::Types::BigInt, required: false, description: "What to save up to, in cents"
    argument :target_on, GraphQL::Types::ISO8601Date, required: false, description: "When the goal should be reached"
    argument :first_minor, GraphQL::Types::BigInt, required: false, description: "What to put in right away, in cents"
    argument :idempotency_key, String,
             required: true, description: "One per attempt; reuse it when retrying an attempt whose outcome is unknown"

    field :pot, Types::SavingsPotType, description: "The new pot"

    def resolve(name:, idempotency_key:, goal_minor: nil, target_on: nil, first_minor: nil)
      answering do
        request = Jwallet::Core::V1::CreatePotRequest.new(
          idempotency: idempotency(idempotency_key), wallet_id:, name:, goal_minor: goal_minor.to_i,
          target_on: target_on.to_s, first_minor: first_minor.to_i
        )
        { pot: savings.create_pot(request, deadline: core_deadline).pot }
      end
    end
  end
end
