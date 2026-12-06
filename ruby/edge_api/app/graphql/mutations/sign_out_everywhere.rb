# frozen_string_literal: true

module Mutations
  # Ends every session of the signed-in buyer, this one included. Tokens
  # issued before now stop working; the buyer signs in again with a code.
  class SignOutEverywhere < BaseMutation
    description "Sign out of every device, this one included"

    field :signed_out, Boolean, null: false
    field :errors, [Types::UserErrorType], null: false

    def resolve
      buyer_id = buyer_id!
      core.buyers.sign_out_everywhere(Jwallet::Core::V1::GetBuyerAccountRequest.new(buyer_id:), deadline: core_deadline)
      BuyerSessions.forget(buyer_id)
      { signed_out: true, errors: [] }
    rescue GRPC::NotFound, GRPC::InvalidArgument
      { signed_out: false, errors: [user_error("NOT_ALLOWED", "Sandbox buyers have no account to sign out of.")] }
    end
  end
end
