# frozen_string_literal: true

module Types
  # What can be done with a gift card.
  class GiftCardStateEnum < BaseEnum
    graphql_name "GiftCardState"

    value "READY", "It can be spent"
    value "CHECKING", "Its payment is being looked into; it cannot be spent for now"
    value "EMPTY", "Nothing is left on it"
    value "CANCELLED", "Its payment did not hold"
    value "SAVED", "It is in somebody else's wallet"
  end
end
