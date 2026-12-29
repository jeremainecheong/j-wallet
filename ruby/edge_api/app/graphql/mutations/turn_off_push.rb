# frozen_string_literal: true

module Mutations
  class TurnOffPush < BaseMutation
    description "No more notifications on this device"

    argument :endpoint, String, required: true

    field :turned_off, Boolean, null: false
    field :errors, [Types::UserErrorType], null: false

    def resolve(endpoint:)
      buyer_id!
      PushDevice.remove(core, audience: "buyer", endpoint:, deadline: core_deadline)
      { turned_off: true, errors: [] }
    rescue GRPC::Unavailable, GRPC::DeadlineExceeded
      { turned_off: false, errors: [user_error("RETRY", "Could not save that. Try again.")] }
    end
  end
end
