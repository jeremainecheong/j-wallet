# frozen_string_literal: true

module Mutations
  # Shared by the wallet mutations: idempotency, validation and mapping core's
  # refusals to user errors.
  class WalletMutation < BaseMutation
    argument :amount_minor, GraphQL::Types::BigInt, required: true, description: "Integer minor units, e.g. cents"
    argument :currency, String, required: false, default_value: "USD"
    argument :idempotency_key, String,
             required: true,
             description: "One per attempt; reuse it when retrying an attempt whose outcome is unknown"

    field :wallet, Types::WalletType, description: "The buyer's wallet after the move"
    field :errors, [Types::UserErrorType], null: false

    private

    def prepare!(idempotency_key)
      @buyer_id = buyer_id!
      raise Wallets::Invalid, "idempotency_key must be 1 to 255 characters" unless idempotency_key.length.between?(1, 255)

      @idempotency = Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{@buyer_id}", key: idempotency_key)
    end

    def own_wallet_id(currency) = Checkout.wallet_id(core, buyer_id: @buyer_id, currency:, deadline: core_deadline)

    def success(currency, extra = {})
      wallet = Wallets.find(core, buyer_id: @buyer_id, currency:, deadline: core_deadline)
      { wallet:, errors: [] }.merge(extra)
    end

    def guarded
      yield
    rescue Wallets::Invalid => e
      failure(:INVALID, e.message)
    rescue GRPC::BadStatus => e
      core_refusal(e)
    end

    def core_refusal(error)
      kyc = Kyc.refusal(error)
      return failure(*kyc) if kyc

      case error
      when GRPC::FailedPrecondition
        failure(:INSUFFICIENT_FUNDS, "Your J-Wallet balance does not cover this amount")
      when GRPC::PermissionDenied then failure(:NOT_ALLOWED, "Test funding is turned off on this server")
      when GRPC::InvalidArgument, GRPC::NotFound then failure(:INVALID, error.details)
      when GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
        failure(:RETRY, "We could not confirm this. Try again; it will not happen twice.")
      else raise error
      end
    end

    def failure(code, message) = { wallet: nil, errors: [user_error(code.to_s, message)] }
  end
end
