# frozen_string_literal: true

module Mutations
  # Moves the change that is waiting without waiting for the end of the day.
  class MoveRoundUps < SavingsMutation
    description "Set the change that is waiting aside now"

    argument :idempotency_key, String,
             required: true, description: "One per attempt; reuse it when retrying an attempt whose outcome is unknown"

    def resolve(idempotency_key:)
      answering do
        request = Jwallet::Core::V1::MoveRoundUpsRequest.new(idempotency: idempotency(idempotency_key), wallet_id:)
        savings.move_round_ups(request, deadline: core_deadline)
        {}
      end
    end
  end
end
