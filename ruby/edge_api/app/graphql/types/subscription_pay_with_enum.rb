# frozen_string_literal: true

module Types
  class SubscriptionPayWithEnum < BaseEnum
    graphql_name "SubscriptionPayWith"

    value "WALLET", "The buyer's balance. With a card as well, the card steps in when the balance is too low"
    value "CARD", "A saved card"
  end
end
