# frozen_string_literal: true

module Mutations
  # The asker takes requests back, or notes that they were paid another way.
  class CloseMoneyRequests < MoneyRequestMutation
    description "Take back open requests, or mark them paid another way"

    argument :ask_id, ID, required: true
    argument :paid_another_way, Boolean, required: false, default_value: false
    argument :request_id, ID, required: false, description: "One person's request; leave out to close every open one"

    field :ask, Types::MoneyAskType

    def resolve(ask_id:, paid_another_way:, request_id: nil)
      request = Jwallet::Core::V1::CloseMoneyRequestsRequest.new(requester_id: buyer_id!, ask_id:, request_id: request_id.to_s,
                                                                 settled: paid_another_way)
      answering { { ask: requests.close_money_requests(request, deadline: core_deadline).ask } }
    end
  end
end
