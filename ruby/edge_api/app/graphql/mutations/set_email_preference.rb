# frozen_string_literal: true

module Mutations
  # Turns one kind of optional email on or off for the signed-in buyer.
  class SetEmailPreference < BaseMutation
    description "Choose whether to get one kind of email"

    argument :category, ID, required: true
    argument :enabled, Boolean, required: true

    field :email_preferences, [Types::EmailPreferenceType], description: "Every choice, after the change"
    field :errors, [Types::UserErrorType], null: false

    def resolve(category:, enabled:)
      preferences = EmailPreferences.set(core, buyer_id: buyer_id!, category:, enabled:, deadline: core_deadline)
      { email_preferences: preferences, errors: [] }
    rescue GRPC::InvalidArgument
      { errors: [user_error("INVALID", "That email is always sent.")] }
    rescue GRPC::Unavailable, GRPC::DeadlineExceeded
      { errors: [user_error("RETRY", "Could not save that. Try again.")] }
    end
  end
end
