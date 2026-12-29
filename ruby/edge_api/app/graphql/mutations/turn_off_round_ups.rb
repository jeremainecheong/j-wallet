# frozen_string_literal: true

module Mutations
  # Stops round-ups. Change that has not moved yet stays in the balance.
  class TurnOffRoundUps < SavingsMutation
    description "Stop round-ups"

    def resolve
      answering do
        savings.turn_off_round_ups(Jwallet::Core::V1::TurnOffRoundUpsRequest.new(wallet_id:), deadline: core_deadline)
        {}
      end
    end
  end
end
