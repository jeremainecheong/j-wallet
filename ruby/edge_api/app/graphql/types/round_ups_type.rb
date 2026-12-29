# frozen_string_literal: true

module Types
  # Every purchase from the balance is rounded up to the next whole dollar and
  # the change set aside, once a day.
  class RoundUpsType < BaseObject
    graphql_name "RoundUps"

    field :pot_id, ID, null: false
    field :multiple, Integer, null: false, description: "1, 2 or 5 times the change"
    field :waiting, MoneyType, null: false, description: "Change that has not moved yet"
    field :purchases, Integer, null: false, description: "How many purchases that is from"
  end
end
