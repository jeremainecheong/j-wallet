# frozen_string_literal: true

module Types
  # Buyer mutations.
  class MutationType < BaseObject
    graphql_name "Mutation"

    field :approve_order, mutation: Mutations::ApproveOrder
    field :demo_sign_in, mutation: Mutations::DemoSignIn
    field :add_test_funds, mutation: Mutations::AddTestFunds
    field :send_money, mutation: Mutations::SendMoney
  end
end
