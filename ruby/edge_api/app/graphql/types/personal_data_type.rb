# frozen_string_literal: true

module Types
  # Where a buyer's own data stands.
  class PersonalDataType < BaseObject
    graphql_name "PersonalData"

    field :delete_at, GraphQL::Types::ISO8601DateTime, description: "When the account will be deleted; null when it stays"
    field :blockers, [String], null: false,
                               description: "What must be settled before the account can be deleted: money_left, money_owed, " \
                                            "payment_under_way, top_up_under_way, refund_under_way, dispute_open, " \
                                            "subscription_open, account_stopped"
  end
end
