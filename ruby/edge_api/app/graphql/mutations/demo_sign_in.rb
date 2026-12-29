# frozen_string_literal: true

module Mutations
  # Sandbox sign-in: issues a signed buyer session token without a password.
  # Off unless the server sets JWALLET_ALLOW_DEMO_SIGNIN=1. It never signs in
  # as a buyer who has an email account: those sign in with a one-time code,
  # or anyone who learned a buyer id (a payee, say) could take the account.
  class DemoSignIn < BaseMutation
    description "Sandbox only: sign in as a buyer id, or as a new buyer"

    argument :buyer_id, ID, required: false, description: "A UUID to reuse a buyer's wallets; omit for a new buyer"

    field :token, String, null: false
    field :viewer, Types::BuyerType, null: false

    UUID = /\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/

    def resolve(buyer_id: nil)
      unless context[:demo_sign_in]
        raise GraphQL::ExecutionError.new("Demo sign-in is disabled on this server", extensions: { "code" => "FORBIDDEN" })
      end
      unless within_limit?(:demo_sign_in)
        raise GraphQL::ExecutionError.new("Too many tries. Wait a few minutes and try again.",
                                          extensions: { "code" => "RATE_LIMITED" })
      end
      if buyer_id && !UUID.match?(buyer_id)
        raise GraphQL::ExecutionError.new("buyerId must be a UUID", extensions: { "code" => "INVALID" })
      end

      buyer_id = buyer_id&.downcase || SecureRandom.uuid
      if account?(buyer_id)
        raise GraphQL::ExecutionError.new("This buyer has an account; sign in with an email code",
                                          extensions: { "code" => "FORBIDDEN" })
      end

      { token: issue_token(buyer_id), viewer: { id: buyer_id } }
    end

    private

    def account?(buyer_id)
      core.buyers.get_buyer_account(Jwallet::Core::V1::GetBuyerAccountRequest.new(buyer_id:), deadline: core_deadline)
      true
    rescue GRPC::NotFound
      false
    end
  end
end
