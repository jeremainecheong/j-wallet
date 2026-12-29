# frozen_string_literal: true

module Mutations
  # Step 2: keeps the passkey, and from now on this session locks itself.
  class AddPasskey < PasskeyMutation
    description "Keep the passkey this device made"

    argument :challenge_id, ID, required: true
    argument :credential, String, required: true, description: "The browser's answer, as JSON"

    field :token, String, description: "As in verifySignIn: replaces the session"
    field :passkeys, [Types::PasskeyType]
    field :errors, [Types::UserErrorType], null: false

    def resolve(challenge_id:, credential:)
      buyer_id = buyer_id!
      return too_often if limited?

      core.passkeys.add_passkey(V1::AddPasskeyRequest.new(buyer_id:, challenge_id:, credential_json: credential,
                                                          name: Passkeys.device(context[:user_agent])), deadline: core_deadline)
      { token: issue_token(buyer_id, locks: true), passkeys: Passkeys.list(core, buyer_id:, deadline: core_deadline), errors: [] }
    rescue *TROUBLE => e
      refused(e)
    end
  end
end
