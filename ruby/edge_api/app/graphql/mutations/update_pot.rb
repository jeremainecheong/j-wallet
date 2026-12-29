# frozen_string_literal: true

module Mutations
  # Changes a pot's name, goal and date, all three at once.
  class UpdatePot < SavingsMutation
    description "Change a pot's name, goal and date; leaving out the goal or date clears it"

    argument :id, ID, required: true
    argument :name, String, required: true, description: "1 to 40 characters"
    argument :goal_minor, GraphQL::Types::BigInt, required: false
    argument :target_on, GraphQL::Types::ISO8601Date, required: false

    field :pot, Types::SavingsPotType

    def resolve(id:, name:, goal_minor: nil, target_on: nil)
      answering do
        request = Jwallet::Core::V1::UpdatePotRequest.new(wallet_id:, pot_id: id, name:, goal_minor: goal_minor.to_i,
                                                          target_on: target_on.to_s)
        { pot: savings.update_pot(request, deadline: core_deadline).pot }
      end
    end
  end
end
