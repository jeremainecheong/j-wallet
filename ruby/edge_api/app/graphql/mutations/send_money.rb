# frozen_string_literal: true

module Mutations
  # Moves money from the signed-in buyer's wallet to another buyer's wallet in
  # the same currency. A ledger transfer only; Stripe is not involved.
  class SendMoney < WalletMutation
    description "Send money from the signed-in buyer's wallet to another buyer"

    argument :to_buyer_id, ID, required: true

    field :transfer_id, ID, description: "Set when the money moved"

    def resolve(to_buyer_id:, amount_minor:, currency:, idempotency_key:)
      guarded do
        prepare!(idempotency_key)
        recipient = recipient!(to_buyer_id)
        amount = Wallets.money!(amount_minor, currency)
        to_wallet_id = Checkout.wallet_id(core, buyer_id: recipient, currency:, deadline: core_deadline)
        request = Jwallet::Core::V1::TransferRequest.new(idempotency: @idempotency, from_wallet_id: own_wallet_id(currency),
                                                         to_wallet_id:, amount:)
        response = core.wallet.transfer(request, deadline: core_deadline)
        success(currency, transfer_id: response.transfer_id)
      end
    end

    private

    def recipient!(to_buyer_id)
      id = to_buyer_id.to_s.strip.downcase
      raise Wallets::Invalid, "Enter the recipient's buyer id (a UUID)" unless Wallets::UUID.match?(id)
      raise Wallets::Invalid, "You cannot send money to yourself" if id == @buyer_id.downcase

      id
    end

    def failure(code, message) = super.merge(transfer_id: nil)
  end
end
