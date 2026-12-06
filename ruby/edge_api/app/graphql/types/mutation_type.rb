# frozen_string_literal: true

module Types
  # Buyer mutations.
  class MutationType < BaseObject
    graphql_name "Mutation"

    field :approve_order, mutation: Mutations::ApproveOrder
    field :demo_sign_in, mutation: Mutations::DemoSignIn
  end
end
