# frozen_string_literal: true

module Mutations
  # Step 2: opens a locked wallet again, or starts a session that locks itself.
  class SignInWithPasskey < PasskeyMutation
    description "Sign in, or unlock the wallet, with a passkey"

    argument :challenge_id, ID, required: true
    argument :credential, String, required: true, description: "The browser's answer, as JSON"

    field :token, String, description: "As in verifySignIn. Null when it opened the session that asked"
    field :viewer, Types::BuyerType
    field :errors, [Types::UserErrorType], null: false

    def resolve(challenge_id:, credential:)
      return too_often if limited?

      locked = context[:locked_buyer_id]
      request = V1::VerifyPasskeyRequest.new(buyer_id: (locked || context[:buyer_id]).to_s, challenge_id:,
                                             credential_json: credential)
      verified = core.passkeys.verify_passkey(request, deadline: core_deadline)
      # The same session goes on, so requests that were waiting are still the same person's.
      token = locked ? reopen : issue_token(verified.buyer_id, locks: true)
      { token:, viewer: { id: verified.buyer_id, email: verified.email }, errors: [] }
    rescue *TROUBLE => e
      refused(e)
    end

    private

    def reopen
      BuyerSessions.unlock(context[:buyer_token])
      nil
    end
  end
end
