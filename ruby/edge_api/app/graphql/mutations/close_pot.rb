# frozen_string_literal: true

module Mutations
  # Closes a pot for good.
  class ClosePot < SavingsMutation
    description "Move what a pot holds back to the balance and close it"

    argument :id, ID, required: true
    argument :idempotency_key, String,
             required: true, description: "One per attempt; reuse it when retrying an attempt whose outcome is unknown"

    def resolve(id:, idempotency_key:)
      answering do
        request = Jwallet::Core::V1::ClosePotRequest.new(idempotency: idempotency(idempotency_key), wallet_id:, pot_id: id)
        savings.close_pot(request, deadline: core_deadline)
        {}
      end
    end
  end
end
