# frozen_string_literal: true

module Mutations
  # A passkey stops working. After the last one, this session no longer locks:
  # there would be nothing to open it with.
  class RemovePasskey < PasskeyMutation
    description "Remove a passkey"

    argument :id, ID, required: true

    field :token, String, description: "Set when the session was replaced, as in verifySignIn"
    field :passkeys, [Types::PasskeyType], description: "The ones that are left"
    field :errors, [Types::UserErrorType], null: false

    def resolve(id:)
      buyer_id = buyer_id!
      left = core.passkeys.remove_passkey(V1::RemovePasskeyRequest.new(buyer_id:, id:), deadline: core_deadline).passkeys.to_a
      { token: (issue_token(buyer_id) if left.empty? && context[:buyer_session]&.locks), passkeys: left, errors: [] }
    rescue *TROUBLE => e
      refused(e)
    end
  end
end
