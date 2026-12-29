# frozen_string_literal: true

module Mutations
  # Step 1 of email sign-in: core emails a six-digit code to the address. On
  # servers with JWALLET_SHOW_SIGN_IN_CODES=1 (sandbox) the code also comes
  # back in devCode, so the page can fill it in.
  class StartSignIn < BaseMutation
    description "Email a one-time sign-in code"

    argument :email, String, required: true

    field :sign_in_id, ID, description: "Pass to verifySignIn with the code"
    field :existing_account, Boolean,
          null: false,
          deprecation_reason: "Always false: sign-in does not reveal whether an address has an account. " \
                              "Use verifySignIn.created after the code is checked."
    field :expires_at, GraphQL::Types::ISO8601DateTime
    field :dev_code, String, description: "Sandbox only: the code, so the page can fill it in"
    field :errors, [Types::UserErrorType], null: false

    def resolve(email:)
      unless SignInCodeLimits.allow?(email, **from)
        return failure(:RATE_LIMITED, "Too many codes. Wait a few minutes and try again.")
      end

      response = core.buyers.start_sign_in(Jwallet::Core::V1::StartSignInRequest.new(email:), deadline: core_deadline)
      Rails.logger.info("sign-in code issued sign_in_id=#{response.sign_in_id}")
      { sign_in_id: response.sign_in_id, existing_account: false,
        expires_at: Time.at(response.expires_at_unix).utc, dev_code: context[:show_sign_in_codes] ? response.code : nil,
        errors: [] }
    rescue GRPC::InvalidArgument
      failure(:INVALID, "Enter a valid email address")
    rescue GRPC::ResourceExhausted
      failure(:RATE_LIMITED, "Too many codes for this address. Wait a few minutes and try again.")
    rescue GRPC::Unavailable, GRPC::DeadlineExceeded
      failure(:RETRY, "We could not send a code. Try again.")
    end

    private

    def failure(code, message) = { existing_account: false, errors: [user_error(code.to_s, message)] }
  end
end
