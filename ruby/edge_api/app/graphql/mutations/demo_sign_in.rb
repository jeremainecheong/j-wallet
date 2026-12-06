# frozen_string_literal: true

module Mutations
  # Sandbox sign-in: issues a signed buyer session token without a password.
  # Off unless the server sets JWALLET_ALLOW_DEMO_SIGNIN=1. Real buyer login
  # is out of scope while J-Wallet runs on test money only.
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
      if buyer_id && !UUID.match?(buyer_id)
        raise GraphQL::ExecutionError.new("buyerId must be a UUID", extensions: { "code" => "INVALID" })
      end

      buyer_id = buyer_id&.downcase || SecureRandom.uuid
      { token: context.fetch(:buyer_tokens).issue(buyer_id), viewer: { id: buyer_id } }
    end
  end
end
