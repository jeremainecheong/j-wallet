# frozen_string_literal: true

module Types
  # A funding option, backed by a hash from Checkout.funding_options.
  class FundingOptionType < BaseObject
    graphql_name "FundingOption"
    description "A way the signed-in buyer could pay this order"

    field :kind, FundingKindEnum, null: false
    field :wallet_id, ID, description: "Set for WALLET"
    field :available, MoneyType, description: "Balance the buyer can spend, for WALLET"
    field :enabled, Boolean, null: false
    field :disabled_reason, String
  end
end
