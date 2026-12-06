# frozen_string_literal: true

module Types
  # J-Wallet's KYC decision about a buyer. Wallet limits follow from it.
  class BuyerTierEnum < BaseEnum
    graphql_name "BuyerTier"

    value "UNVERIFIED", "No profile yet: a small balance, no sending money to people"
    value "BASIC", "Name and country on file: moderate limits"
    value "VERIFIED", "Identity document checked by Stripe Identity: the highest limits"
  end
end
