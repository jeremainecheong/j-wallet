# frozen_string_literal: true

module Types
  # "When my balance drops below threshold, add amount."
  class AutoTopUpType < BaseObject
    graphql_name "AutoTopUp"

    field :bank_account_id, ID, description: "Where the money comes from: a bank account"
    field :card_id, ID, description: "Or a saved card"
    field :threshold, MoneyType, null: false
    field :amount, MoneyType, null: false
    field :monthly_cap, MoneyType, null: false, description: "The most to add in any 30 days"
    field :paused, Boolean, null: false, description: "A payment came back or a card said no; the buyer must turn it on again"
    field :paused_reason, String, description: "returned, card_declined or card_removed"
    field :reached_monthly_cap, Boolean, null: false

    def bank_account_id = object.bank_account_id.presence
    def card_id = object.card_id.presence
    def paused_reason = object.paused_reason.presence
    def reached_monthly_cap = object.skipped_reason == "monthly_limit"
  end
end
