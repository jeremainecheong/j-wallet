# frozen_string_literal: true

module Types
  # Proof that a payment is in the sealed books, for the reader's own device to check.
  class SealedReceiptType < BaseObject
    graphql_name "SealedReceipt"

    field :receipt, String,
          description: "A jwallet-receipt-v1 file as JSON; null until the payment is sealed, which takes seconds"

    def receipt = object.receipt.presence
  end
end
