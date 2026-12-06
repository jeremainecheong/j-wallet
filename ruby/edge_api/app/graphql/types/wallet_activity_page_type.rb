# frozen_string_literal: true

module Types
  # A page of the wallet's statement, newest first.
  class WalletActivityPageType < BaseObject
    graphql_name "WalletActivityPage"

    field :entries, [WalletActivityEntryType], null: false
    field :next_cursor, String, description: "Pass as 'after' for older entries; null on the last page"
  end
end
