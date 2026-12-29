# frozen_string_literal: true

module Mutations
  # Step 1 of signing in, or unlocking the wallet, with a passkey.
  class StartPasskeySignIn < PasskeyMutation
    description "Ask the device to prove it holds a passkey"

    field :challenge_id, ID, description: "Pass to signInWithPasskey"
    field :options, String, description: "JSON for the browser's PublicKeyCredential.parseRequestOptionsFromJSON"
    field :errors, [Types::UserErrorType], null: false

    # When we know whose wallet it is, only their passkeys will do.
    def resolve
      return too_often if limited?

      buyer_id = context[:locked_buyer_id] || context[:buyer_id]
      started = core.passkeys.start_passkey_sign_in(V1::StartPasskeySignInRequest.new(buyer_id: buyer_id.to_s),
                                                    deadline: core_deadline)
      { challenge_id: started.challenge_id, options: started.options_json, errors: [] }
    rescue *TROUBLE => e
      refused(e)
    end
  end
end
