# frozen_string_literal: true

module Types
  # Where a top-up stands. A card top-up is credited once the card is charged;
  # a bank top-up may be credited in part before that (Topup.usableNow).
  class TopupStatusEnum < BaseEnum
    graphql_name "TopupStatus"

    value "PENDING", "The payment is in progress"
    value "SUCCEEDED", "The money arrived and is all in the wallet"
    value "FAILED", "The payment did not go through; the wallet is unchanged"
    value "RETURNED", "The money went back; what the wallet had been given was taken back or is owed"
  end
end
