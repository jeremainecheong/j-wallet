# frozen_string_literal: true

module Types
  # A page of a pot's moves, newest first.
  class SavingsMovePageType < BaseObject
    graphql_name "SavingsMovePage"

    field :entries, [SavingsMoveType], null: false
    field :next_cursor, String, description: "Pass as 'after' for older moves; null on the last page"
  end
end
