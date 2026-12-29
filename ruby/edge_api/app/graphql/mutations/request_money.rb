# frozen_string_literal: true

module Mutations
  # Asks people for money: one person for an amount, or several for their
  # shares of a bill.
  class RequestMoney < MoneyRequestMutation
    description "Ask people for money, or split a bill between them"

    # One person's share.
    class ShareInput < Types::BaseInputObject
      graphql_name "MoneyShareInput"

      argument :amount_minor, GraphQL::Types::BigInt, required: true
      argument :email, String, required: true, description: "They need no account yet"
    end

    argument :currency, String, required: false, default_value: "USD"
    argument :idempotency_key, String, required: true, description: "One per attempt; reuse it when retrying"
    argument :note, String, required: false, default_value: "", description: "What it is for, up to 80 characters, no links"
    argument :order_id, ID, required: false, description: "The buyer's own past payment that is being split"
    argument :own_share_minor, GraphQL::Types::BigInt, required: false, default_value: 0,
                                                       description: "What the buyer covers of the total"
    argument :shares, [ShareInput], required: true, description: "1 to 20 people; with ownShareMinor they add up to the total"
    argument :total_minor, GraphQL::Types::BigInt, required: true

    field :ask, Types::MoneyAskType, description: "Set when everyone was asked"

    def resolve(total_minor:, currency:, own_share_minor:, shares:, note:, idempotency_key:, order_id: nil)
      requester_id = buyer_id!
      answering do
        total = Wallets.money!(total_minor, currency)
        shares = shares.map { |share| Jwallet::Core::V1::ShareInput.new(email: share.email, amount_minor: share.amount_minor.to_i) }
        request = Jwallet::Core::V1::CreateAskRequest.new(idempotency: idempotency(requester_id, idempotency_key), requester_id:,
                                                          total:, own_share_minor: own_share_minor.to_i, shares:, note:,
                                                          order_id: order_id.to_s)
        { ask: requests.create_ask(request, deadline: core_deadline).ask }
      end
    end
  end
end
