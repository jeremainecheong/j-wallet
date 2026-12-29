# frozen_string_literal: true

module Types
  # Base for buyer object types, with helpers for calling core.
  class BaseObject < GraphQL::Schema::Object
    include SignedIn

    private

    def core = context.fetch(:core)
    def core_deadline = CoreClient.deadline
  end
end
