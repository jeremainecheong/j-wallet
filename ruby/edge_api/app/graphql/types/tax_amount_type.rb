# frozen_string_literal: true

module Types
  # How much of a price is tax at one rate.
  class TaxAmountType < BaseObject
    graphql_name "TaxAmount"

    field :name, String, null: false, description: "What the shop calls it, such as GST"
    field :percent_ppm, Integer, null: false, description: "The rate in parts per million: 88750 is 8.875%"
    field :amount, MoneyType, null: false

    # What the types that have taxes resolve them with.
    def self.of(taxes, currency)
      taxes.map do |tax|
        amount = Jwallet::Core::V1::Money.new(amount_minor: tax.amount_minor, currency:)
        { name: tax.name, percent_ppm: tax.percent_ppm, amount: }
      end
    end
  end
end
