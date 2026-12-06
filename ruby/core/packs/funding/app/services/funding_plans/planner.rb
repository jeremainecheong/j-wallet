# frozen_string_literal: true

module FundingPlans
  # Pure planning: which splits of an amount a wallet balance and an optional
  # card can fund. Reads nothing and reserves nothing.
  module Planner
    module_function

    def options(amount:, balance:, card:)
      plans = []
      plans << option("WALLET", amount, 0) if balance >= amount
      plans << option("SPLIT", balance, amount - balance) if card && balance.positive? && balance < amount
      plans << option("CARD", 0, amount) if card
      plans
    end

    def option(kind, wallet_amount, card_amount)
      { "kind" => kind, "wallet_amount_minor" => wallet_amount, "card_amount_minor" => card_amount }
    end
    private_class_method :option
  end
end
