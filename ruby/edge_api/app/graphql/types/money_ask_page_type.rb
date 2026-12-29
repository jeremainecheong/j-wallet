# frozen_string_literal: true

module Types
  # A page of what the buyer asked for, newest first.
  class MoneyAskPageType < BaseObject
    graphql_name "MoneyAskPage"

    field :entries, [MoneyAskType], null: false
    field :next_cursor, String, description: "Pass as 'after' for older entries; null on the last page"
  end
end
