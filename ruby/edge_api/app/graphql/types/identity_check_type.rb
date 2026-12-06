# frozen_string_literal: true

module Types
  # The outcome of the buyer's latest identity check. Never the evidence.
  class IdentityCheckType < BaseObject
    graphql_name "IdentityCheck"

    field :id, ID, null: false, method: :check_id
    field :status, IdentityCheckStatusEnum, null: false
    field :last_error_code, String, description: "Why the last attempt failed, e.g. document_expired"
    field :current, Boolean, null: false, description: "False when the profile changed after this check"

    def last_error_code = object.last_error_code.presence
  end
end
