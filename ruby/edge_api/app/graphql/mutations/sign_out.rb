# frozen_string_literal: true

module Mutations
  # Ends this session only. The token stops working at once, so a copy of it
  # is worth nothing afterwards.
  class SignOut < BaseMutation
    description "Sign out of this device"

    argument :push_endpoint, String, required: false, description: "This browser's address for notifications, which stop with it"

    field :signed_out, Boolean, null: false

    # Notifications stop even when the session had already run out.
    def resolve(push_endpoint: nil)
      PushDevice.forget(core, audience: "buyer", endpoint: push_endpoint, deadline: core_deadline)
      BuyerSessions.end(context[:buyer_token], context[:buyer_session]) if context[:buyer_id] || context[:locked_buyer_id]
      { signed_out: true }
    end
  end
end
