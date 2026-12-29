# frozen_string_literal: true

module Mutations
  # Emails someone about an open request again.
  class RemindMoneyRequest < MoneyRequestMutation
    description "Remind someone of a request: once a day, three times at most"

    argument :id, ID, required: true

    field :ask, Types::MoneyAskType

    def resolve(id:)
      request = Jwallet::Core::V1::RemindMoneyRequestRequest.new(id:, requester_id: buyer_id!)
      answering { { ask: requests.remind_money_request(request, deadline: core_deadline).ask } }
    end
  end
end
