# frozen_string_literal: true

module Mutations
  # Lets someone ask the buyer for money again.
  class UnblockRequester < MoneyRequestMutation
    description "Let someone you blocked ask you for money again"

    argument :requester_id, ID, required: true

    field :blocked_requesters, [Types::BlockedRequesterType], description: "Who is still blocked"

    def resolve(requester_id:)
      request = Jwallet::Core::V1::UnblockRequesterRequest.new(buyer_id: buyer_id!, requester_id:)
      answering { { blocked_requesters: requests.unblock_requester(request, deadline: core_deadline).blocked } }
    end
  end
end
