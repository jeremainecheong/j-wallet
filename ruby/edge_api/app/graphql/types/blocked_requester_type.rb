# frozen_string_literal: true

module Types
  # Someone whose money requests the buyer never sees.
  class BlockedRequesterType < BaseObject
    graphql_name "BlockedRequester"

    field :email, String, null: false
    field :id, ID, null: false, method: :requester_id
  end
end
