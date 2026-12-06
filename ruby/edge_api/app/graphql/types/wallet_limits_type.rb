# frozen_string_literal: true

module Types
  # The buyer's wallet limits, in minor units of each wallet's currency. A null
  # limit means none.
  class WalletLimitsType < BaseObject
    graphql_name "WalletLimits"

    field :max_balance_minor, GraphQL::Types::BigInt, description: "Most a wallet may hold"
    field :topup_window_minor, GraphQL::Types::BigInt, description: "Most the buyer may top up per window"
    field :send_window_minor, GraphQL::Types::BigInt, description: "Most the buyer may send to people per window"
    field :max_send_minor, GraphQL::Types::BigInt, null: false, description: "Most one transfer may send; 0 means none"
    field :window_days, Integer, null: false

    def max_balance_minor = object.has_max_balance_minor? ? object.max_balance_minor : nil
    def topup_window_minor = object.has_topup_window_minor? ? object.topup_window_minor : nil
    def send_window_minor = object.has_send_window_minor? ? object.send_window_minor : nil
  end
end
