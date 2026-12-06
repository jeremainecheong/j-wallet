# frozen_string_literal: true

module Mutations
  # Base for buyer mutations, with helpers for calling core.
  class BaseMutation < GraphQL::Schema::RelayClassicMutation
    object_class Types::BaseObject
    input_object_class Types::BaseInputObject

    private

    def core = context.fetch(:core)
    def core_deadline = Time.now + context.fetch(:core_timeout, 5)

    def buyer_id!
      context[:buyer_id] or raise GraphQL::ExecutionError.new("Sign in to continue", extensions: { "code" => "UNAUTHENTICATED" })
    end

    def user_error(code, message) = { code:, message: }
  end
end
