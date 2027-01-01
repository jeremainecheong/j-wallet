# frozen_string_literal: true

module Types
  # How a buyer funds a payment.
  class FundingKindEnum < BaseEnum
    graphql_name "FundingKind"

    value "WALLET", "The buyer's jwallet balance"
    value "CARD", "A card through Stripe"
    value "SPLIT", "Part from the jwallet balance, the rest by card"
  end
end
