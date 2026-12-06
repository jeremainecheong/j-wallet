# frozen_string_literal: true

module Types
  # An expected refusal the buyer can act on, returned in a payload rather
  # than as a GraphQL error.
  class UserErrorType < BaseObject
    graphql_name "UserError"

    field :code, UserErrorCodeEnum, null: false
    field :message, String, null: false
  end
end
