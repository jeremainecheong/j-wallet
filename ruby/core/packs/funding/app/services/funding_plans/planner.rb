# frozen_string_literal: true

module FundingPlans
  # Pure planning: which splits of an amount a wallet balance and an optional
  # card can fund. A split spends the balance but leaves the card at least what
  # Stripe will charge. Reads nothing and reserves nothing.
  module Planner
    module_function

    def options(amount:, balance:, card:)
      plans = []
      plans << option("WALLET", amount, 0) if balance >= amount
      return plans unless card

      from_wallet = [balance, amount - Payments::CardPayments::MINIMUM].min
      plans << option("SPLIT", from_wallet, amount - from_wallet) if from_wallet.positive? && balance < amount
      plans << option("CARD", 0, amount) if amount >= Payments::CardPayments::MINIMUM
      plans
    end

    def option(kind, wallet_amount, card_amount)
      { "kind" => kind, "wallet_amount_minor" => wallet_amount, "card_amount_minor" => card_amount }
    end
    private_class_method :option
  end
end
