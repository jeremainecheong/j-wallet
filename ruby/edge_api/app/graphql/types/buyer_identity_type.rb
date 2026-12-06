# frozen_string_literal: true

module Types
  # The buyer's KYC state: tier, the limits it gives, and what to do next.
  class BuyerIdentityType < BaseObject
    graphql_name "BuyerIdentity"

    field :tier, BuyerTierEnum, null: false
    field :limits, WalletLimitsType, null: false
    field :profile, BuyerProfileType
    field :verification, IdentityCheckType, description: "The latest identity check"
    field :next_action, IdentityNextActionEnum, null: false
    field :restricted_products, [String], null: false, description: "Products J-Wallet has paused: top_up, send_money"

    def next_action = object.next_action.upcase
    def restricted_products = object.restrictions.reject(&:lifted).map(&:product).uniq
  end
end
