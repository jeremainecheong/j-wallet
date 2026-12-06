# frozen_string_literal: true

module Types
  # Base for buyer object types, with helpers for calling core.
  class BaseObject < GraphQL::Schema::Object
    private

    def core = context.fetch(:core)
    def core_deadline = CoreClient.deadline

    # The signed-in buyer's id, or an UNAUTHENTICATED error.
    def buyer_id!
      context[:buyer_id] or raise GraphQL::ExecutionError.new("Sign in to continue", extensions: { "code" => "UNAUTHENTICATED" })
    end
  end
end
