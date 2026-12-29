# frozen_string_literal: true

module Mutations
  # Pays a request from the buyer's balance. Paid at most once, whatever keys are used.
  class PayMoneyRequest < MoneyRequestMutation
    description "Pay a money request from the wallet"

    argument :id, ID, required: true
    argument :idempotency_key, String, required: true, description: "One per attempt; reuse it when retrying"

    field :request, Types::MoneyRequestType
    field :transfer_id, ID, description: "Set when the money moved"
    field :wallet, Types::WalletType, description: "The buyer's wallet after paying"

    def resolve(id:, idempotency_key:)
      buyer_id = buyer_id!
      answering do
        pay = Jwallet::Core::V1::PayMoneyRequestRequest.new(idempotency: idempotency(buyer_id, idempotency_key), id:, buyer_id:)
        transfer_id = requests.pay_money_request(pay, deadline: core_deadline).transfer_id
        request = MoneyRequests.find(core, id, viewer_id: buyer_id, deadline: core_deadline)
        { transfer_id:, request:,
          wallet: Wallets.find(core, buyer_id:, currency: request.amount.currency, deadline: core_deadline) }
      end
    end
  end
end
