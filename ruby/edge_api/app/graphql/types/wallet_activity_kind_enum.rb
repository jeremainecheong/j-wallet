# frozen_string_literal: true

module Types
  # What moved a wallet's balance.
  class WalletActivityKindEnum < BaseEnum
    graphql_name "WalletActivityKind"

    value "TEST_FUNDS", "Sandbox money from the platform's test account"
    value "CARD_TOP_UP", "Money added from a card"
    value "TRANSFER_SENT", "Sent to another buyer"
    value "TRANSFER_RECEIVED", "Received from another buyer"
    value "ORDER_PAYMENT", "Paid an order, or held the balance part of a split payment"
    value "PAYMENT_RELEASED", "A held split-payment amount came back because the card part failed"
    value "REFUND", "A merchant refunded an order"
    value "CARD_PAYMENT", "Paid an order by card: part of the purchase history, the balance is untouched"
    value "CARD_REFUND", "A merchant refunded a card payment to the card: the balance is untouched"
    value "PREPAID_PAYMENT", "Paid an order with a gift card or a deal: the balance is untouched"
    value "PREPAID_REFUND", "Came back to a gift card or a deal: the balance is untouched"
    value "BANK_TOP_UP", "Money added from a bank account: part at once, the rest when it arrives"
    value "TOP_UP_RETURNED", "A top-up that went back to where it came from"
    value "OWED_REPAID", "Paid back what the wallet owed for a returned top-up"
    value "POT_DEPOSIT", "Set aside in a savings pot"
    value "POT_WITHDRAWAL", "Taken back out of a savings pot"
    value "ROUND_UP", "The change from purchases, set aside in a savings pot"
    value "OTHER", "A movement this API does not name yet"
  end
end
