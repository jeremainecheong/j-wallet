# frozen_string_literal: true

module Mutations
  # Says no to a request. Needs no sign-in: like the checkout link, the id
  # from the email is what lets someone answer, account or not.
  class DeclineMoneyRequest < MoneyRequestMutation
    description "Decline a money request, and optionally never hear from that person again"

    argument :block, Boolean, required: false, default_value: false,
                              description: "Also hide everything this person asks for later; they are not told"
    argument :id, ID, required: true

    field :request, Types::MoneyRequestType

    def resolve(id:, block:)
      block &&= !SharedDemo.on?
      answering do
        { request: requests.decline_money_request(Jwallet::Core::V1::DeclineMoneyRequestRequest.new(id:, block:),
                                                  deadline: core_deadline).request }
      end
    end
  end
end
