# frozen_string_literal: true

module Types
  # Why a pot's balance changed.
  class SavingsMoveKindEnum < BaseEnum
    graphql_name "SavingsMoveKind"

    value "BY_HAND", "The buyer moved it"
    value "ROUND_UP", "The change from purchases"
    value "SCHEDULED", "A deposit the buyer planned"
    value "CLOSING", "The pot was closed and its money went back to the wallet"
  end
end
