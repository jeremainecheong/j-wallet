# frozen_string_literal: true

module Mutations
  # Turns round-ups on, or changes where they go.
  class SetRoundUps < SavingsMutation
    description "Set the change from every purchase aside in a pot"

    argument :pot_id, ID, required: true
    argument :multiple, Integer, required: false, default_value: 1, description: "1, 2 or 5 times the change"

    def resolve(pot_id:, multiple:)
      answering do
        savings.set_round_ups(Jwallet::Core::V1::SetRoundUpsRequest.new(wallet_id:, pot_id:, multiple:), deadline: core_deadline)
        {}
      end
    end
  end
end
