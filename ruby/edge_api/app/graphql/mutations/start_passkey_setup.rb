# frozen_string_literal: true

module Mutations
  # Step 1 of making a passkey on this device.
  class StartPasskeySetup < PasskeyMutation
    description "Ask the device to make a passkey"

    field :challenge_id, ID, description: "Pass to addPasskey"
    field :options, String, description: "JSON for the browser's PublicKeyCredential.parseCreationOptionsFromJSON"
    field :errors, [Types::UserErrorType], null: false

    def resolve
      buyer_id = buyer_id!
      return too_often if limited?

      started = core.passkeys.start_passkey_setup(V1::StartPasskeySetupRequest.new(buyer_id:), deadline: core_deadline)
      { challenge_id: started.challenge_id, options: started.options_json, errors: [] }
    rescue *TROUBLE => e
      refused(e)
    end
  end
end
