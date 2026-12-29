# frozen_string_literal: true

module Mutations
  # Step 2 of email sign-in: trades the code for a buyer session token. The
  # first successful sign-in for an address creates the account.
  class VerifySignIn < BaseMutation
    description "Sign in with the code from startSignIn"

    argument :sign_in_id, ID, required: true
    argument :code, String, required: true

    field :token, String, description: "Send as 'Authorization: Bearer <token>'"
    field :viewer, Types::BuyerType
    field :created, Boolean, null: false, description: "True when this sign-in created the account"
    field :errors, [Types::UserErrorType], null: false

    def resolve(sign_in_id:, code:)
      return failure(:RATE_LIMITED, "Too many tries. Wait a few minutes and try again.") unless within_limit?(:verify_sign_in)

      request = Jwallet::Core::V1::VerifySignInRequest.new(sign_in_id:, code: code.gsub(/\s/, ""))
      response = core.buyers.verify_sign_in(request, deadline: core_deadline)
      account = response.account
      SignInCodeLimits.answered(account.email, **from)
      { token: issue_token(account.buyer_id),
        viewer: { id: account.buyer_id, email: account.email }, created: response.created, errors: [] }
    rescue GRPC::Unauthenticated => e
      expired = e.metadata["error-code"] == "code_expired"
      failure(expired ? :CODE_EXPIRED : :CODE_INVALID, e.details)
    rescue GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not check the code. Try again.")
    end

    private

    def failure(code, message)
      { token: nil, viewer: nil, created: false, errors: [user_error(code.to_s, message.sub(/\A./, &:upcase))] }
    end
  end
end
