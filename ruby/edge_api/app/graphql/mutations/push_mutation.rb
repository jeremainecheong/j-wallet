# frozen_string_literal: true

module Mutations
  # Base for what a buyer changes about notifications. Subclasses define change(**) to call core.
  class PushMutation < BaseMutation
    field :push, Types::PushSettingsType, description: "Notifications on this device, after the change"
    field :errors, [Types::UserErrorType], null: false

    def resolve(**)
      { push: change(owner: "buyer:#{buyer_id!}", deadline: core_deadline, **), errors: [] }
    rescue GRPC::InvalidArgument
      { errors: [user_error("INVALID", "This browser's notifications do not work with jwallet.")] }
    rescue GRPC::Unavailable, GRPC::DeadlineExceeded
      { errors: [user_error("RETRY", "Could not save that. Try again.")] }
    end
  end
end
