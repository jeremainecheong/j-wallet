# frozen_string_literal: true

module Types
  # A linked bank account, backed by a Jwallet::Core::V1::BankAccount.
  class BankAccountType < BaseObject
    graphql_name "BankAccount"

    field :id, ID, null: false
    field :bank_name, String, null: false
    field :last4, String, null: false
    field :account_type, String, null: false, description: "checking or savings"
    field :blocked, Boolean, null: false, description: "The bank refuses payments from it; link another one"
    field :instant_left, MoneyType, null: false, description: "How much of a top-up from it would be usable at once"
    field :instant_limit, MoneyType, null: false, description: "The most that can be usable before the bank has paid"
  end
end
