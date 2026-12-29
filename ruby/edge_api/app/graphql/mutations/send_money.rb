# frozen_string_literal: true

module Mutations
  # Moves money from the signed-in buyer's wallet to another buyer's wallet in
  # the same currency. A ledger transfer only; Stripe is not involved.
  class SendMoney < WalletMutation
    description "Send money from the signed-in buyer's wallet to another buyer"

    include Recipients

    argument :to_email, String, required: false, description: "The recipient's sign-in email; give this or toBuyerId"
    argument :to_buyer_id, ID, required: false, description: "The recipient's buyer id; give this or toEmail"

    field :transfer_id, ID, description: "Set when the money moved"

    def resolve(amount_minor:, currency:, idempotency_key:, to_buyer_id: nil, to_email: nil)
      guarded do
        prepare!(idempotency_key)
        recipient = find_recipient(to_email:, to_buyer_id:)
        amount = Wallets.money!(amount_minor, currency)
        to_wallet_id = Checkout.wallet_id(core, buyer_id: recipient, currency:, deadline: core_deadline)
        request = Jwallet::Core::V1::TransferRequest.new(idempotency: @idempotency, from_wallet_id: own_wallet_id(currency),
                                                         to_wallet_id:, amount:)
        response = core.wallet.transfer(request, deadline: core_deadline)
        success(currency, transfer_id: response.transfer_id)
      end
    end

    private

    def guarded
      super
    rescue Refused => e
      failure(e.code, e.message)
    end

    def failure(code, message) = super.merge(transfer_id: nil)
  end
end
