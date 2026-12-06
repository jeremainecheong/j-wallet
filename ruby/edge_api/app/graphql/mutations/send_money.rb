# frozen_string_literal: true

module Mutations
  # Moves money from the signed-in buyer's wallet to another buyer's wallet in
  # the same currency. A ledger transfer only; Stripe is not involved.
  class SendMoney < WalletMutation
    description "Send money from the signed-in buyer's wallet to another buyer"

    argument :to_email, String, required: false, description: "The recipient's sign-in email; give this or toBuyerId"
    argument :to_buyer_id, ID, required: false, description: "The recipient's buyer id; give this or toEmail"

    field :transfer_id, ID, description: "Set when the money moved"

    def resolve(amount_minor:, currency:, idempotency_key:, to_buyer_id: nil, to_email: nil)
      guarded do
        prepare!(idempotency_key)
        recipient = to_email.present? ? recipient_by_email!(to_email, to_buyer_id) : recipient!(to_buyer_id)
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
      raise Wallets::Invalid, "Enter the recipient's email or buyer id" if id.empty?
      raise Wallets::Invalid, "Enter the recipient's buyer id (a UUID)" unless Wallets::UUID.match?(id)
      raise Wallets::Invalid, "You cannot send money to yourself" if id == @buyer_id.downcase

      id
    end

    # Only buyers who have signed up can receive: money is never parked for an
    # address nobody controls yet.
    def recipient_by_email!(email, to_buyer_id)
      raise Wallets::Invalid, "Give the recipient's email or buyer id, not both" if to_buyer_id.present?

      account = core.buyers.find_buyer_by_email(Jwallet::Core::V1::FindBuyerByEmailRequest.new(email:),
                                                deadline: core_deadline).account
      recipient!(account.buyer_id)
    rescue GRPC::NotFound
      raise Recipient, "Nobody has a J-Wallet account with that email yet"
    rescue GRPC::InvalidArgument
      raise Wallets::Invalid, "Enter a valid email address"
    end

    # The address has no account: its own code, so the app can say so.
    class Recipient < StandardError; end

    def guarded
      super
    rescue Recipient => e
      failure(:NOT_FOUND, e.message)
    end

    def failure(code, message) = super.merge(transfer_id: nil)
  end
end
