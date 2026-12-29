# frozen_string_literal: true

module Types
  # What the buyer paid shops, from the balance and by saved card, less
  # rewards and what came back.
  class SpendingType < BaseObject
    graphql_name "Spending"

    # At one shop in one month.
    class ShopType < BaseObject
      graphql_name "ShopSpending"

      field :merchant_id, ID, null: false
      field :merchant_name, String, null: false
      field :amount, MoneyType, null: false
      field :purchases, Integer, null: false

      def amount = Spent.of(object.amount_minor)
    end

    # One calendar month where the buyer is.
    class MonthType < BaseObject
      graphql_name "SpendingMonth"

      field :month, String, null: false, description: "YYYY-MM"
      field :amount, MoneyType, null: false
      field :purchases, Integer, null: false
      field :shops, [ShopType], null: false, description: "Most spent first"

      def amount = Spent.of(object.amount_minor)
    end

    # What the buyer means to spend in a month. It never stops a payment.
    class BudgetType < BaseObject
      graphql_name "Budget"

      field :merchant_id, ID, description: "Null for the budget on everything"
      field :merchant_name, String
      field :amount, MoneyType, null: false
      field :spent, MoneyType, null: false, description: "This month so far"

      def merchant_id = object.merchant_id.presence
      def merchant_name = object.merchant_name.presence
      def amount = Spent.of(object.amount_minor)
      def spent = Spent.of(object.spent_minor)
    end

    # Buyers' wallets hold dollars only.
    module Spent
      def self.of(amount_minor) = Jwallet::Core::V1::Money.new(amount_minor:, currency: "USD")
    end

    field :months, [MonthType], null: false, description: "Oldest first, this month last, empty months included"
    field :budgets, [BudgetType], null: false, description: "The one on everything first"
  end
end
