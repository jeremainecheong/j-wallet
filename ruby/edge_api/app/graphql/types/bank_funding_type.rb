# frozen_string_literal: true

module Types
  # Money from the buyer's bank: accounts, what is on its way, what is owed.
  class BankFundingType < BaseObject
    graphql_name "BankFunding"

    field :accounts, [BankAccountType], null: false
    field :arrives_on, GraphQL::Types::ISO8601Date, null: false, description: "When a top-up started now should have arrived"
    field :incoming, [TopupType], null: false, description: "Top-ups on their way, oldest first"
    field :unpaid, [TopupType], null: false, description: "Top-ups the bank did not pay lately; nothing had been added for them"
    field :held, MoneyType, null: false, description: "The part of the balance shops can be paid with, but people cannot be sent"
    field :owed, MoneyType, null: false, description: "What the wallet owes for a top-up that came back"
    field :auto_top_up, AutoTopUpType, description: "Null when off"

    def arrives_on = Date.iso8601(object.arrives_on)
    def auto_top_up = object.auto_topup
  end
end
