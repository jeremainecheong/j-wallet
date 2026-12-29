# frozen_string_literal: true

module Types
  # What a wallet has set aside.
  class SavingsType < BaseObject
    graphql_name "Savings"

    field :pots, [SavingsPotType], null: false, description: "Open pots, oldest first"
    field :total, MoneyType, null: false, description: "What they hold together, on top of the wallet's available balance"
    field :round_ups, RoundUpsType, description: "Null when off"
  end
end
