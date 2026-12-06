# frozen_string_literal: true

module Types
  # A funding option, backed by a hash from Checkout.funding_options.
  class FundingOptionType < BaseObject
    graphql_name "FundingOption"
    description "A way the signed-in buyer could pay this order"

    field :kind, FundingKindEnum, null: false
    field :wallet_id, ID, description: "Set for WALLET"
    field :available, MoneyType, description: "Balance the buyer can spend, for WALLET and SPLIT"
    field :wallet_amount, MoneyType, description: "For SPLIT: the suggested wallet leg (the whole balance)"
    field :card_amount, MoneyType, description: "For SPLIT: the rest, charged to the card"
    field :enabled, Boolean, null: false
    field :disabled_reason, String
  end
end
