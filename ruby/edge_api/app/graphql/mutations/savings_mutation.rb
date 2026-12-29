# frozen_string_literal: true

module Mutations
  # Shared by the savings mutations. Each answers with the wallet, whose
  # balance and pots may both have changed.
  class SavingsMutation < BaseMutation
    CURRENCY = "USD"

    field :wallet, Types::WalletType, description: "The buyer's wallet afterwards"
    field :errors, [Types::UserErrorType], null: false

    private

    def savings = core.savings
    def wallet_id = @wallet_id ||= Checkout.wallet_id(core, buyer_id: buyer_id!, currency: CURRENCY, deadline: core_deadline)

    # Runs the block, whose hash is added to the answer; a refusal answers
    # with errors only.
    def answering
      extra = yield
      { errors: [], wallet: Wallets.find(core, buyer_id: buyer_id!, currency: CURRENCY, deadline: core_deadline),
        **(extra.is_a?(Hash) ? extra : {}) }
    rescue Wallets::Invalid => e
      { errors: [user_error("INVALID", e.message)] }
    rescue GRPC::Aborted, GRPC::Unavailable, GRPC::DeadlineExceeded
      { errors: [user_error("RETRY", "We could not confirm this. Try again; it will not happen twice.")] }
    rescue GRPC::BadStatus => e
      refusal = Kyc.refusal(e) || Savings.refusal(e) or raise
      { errors: [user_error(*refusal)] }
    end

    def idempotency(key)
      raise Wallets::Invalid, "idempotency_key must be 1 to 255 characters" unless key.length.between?(1, 255)

      Jwallet::Core::V1::IdempotencyContext.new(actor: "buyer:#{buyer_id!}", key:)
    end
  end
end
