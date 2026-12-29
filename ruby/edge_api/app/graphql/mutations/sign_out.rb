# frozen_string_literal: true

module Mutations
  # Ends this session only. The token stops working at once, so a copy of it
  # is worth nothing afterwards.
  class SignOut < BaseMutation
    description "Sign out of this device"

    field :signed_out, Boolean, null: false

    def resolve
      BuyerSessions.end(context[:buyer_token], context[:buyer_session]) if context[:buyer_id] || context[:locked_buyer_id]
      { signed_out: true }
    end
  end
end
