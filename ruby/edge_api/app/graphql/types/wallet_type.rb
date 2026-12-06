# frozen_string_literal: true

module Types
  # The buyer's stored-value wallet in one currency.
  class WalletType < BaseObject
    graphql_name "Wallet"

    field :id, ID, null: false
    field :currency, String, null: false
    field :available, MoneyType, null: false, description: "What the buyer can spend now"
  end
end
