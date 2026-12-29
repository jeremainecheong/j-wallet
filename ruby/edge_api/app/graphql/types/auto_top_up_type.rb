# frozen_string_literal: true

module Types
  # "When my balance drops below threshold, add amount."
  class AutoTopUpType < BaseObject
    graphql_name "AutoTopUp"

    field :bank_account_id, ID, null: false
    field :threshold, MoneyType, null: false
    field :amount, MoneyType, null: false
    field :monthly_cap, MoneyType, null: false, description: "The most to add in any 30 days"
    field :paused, Boolean, null: false, description: "A payment came back; the buyer must turn it on again"
    field :reached_monthly_cap, Boolean, null: false

    def reached_monthly_cap = object.skipped_reason == "monthly_limit"
  end
end
