# frozen_string_literal: true

module Types
  # Buyer mutations.
  class MutationType < BaseObject
    graphql_name "Mutation"

    field :approve_order, mutation: Mutations::ApproveOrder
    field :demo_sign_in, mutation: Mutations::DemoSignIn
    field :start_sign_in, mutation: Mutations::StartSignIn
    field :verify_sign_in, mutation: Mutations::VerifySignIn
    field :add_test_funds, mutation: Mutations::AddTestFunds
    field :send_money, mutation: Mutations::SendMoney
    field :top_up_wallet, mutation: Mutations::TopUpWallet
    field :submit_buyer_profile, mutation: Mutations::SubmitBuyerProfile
    field :start_identity_verification, mutation: Mutations::StartIdentityVerification
    field :verify_identity_for_test, mutation: Mutations::VerifyIdentityForTest
  end
end
