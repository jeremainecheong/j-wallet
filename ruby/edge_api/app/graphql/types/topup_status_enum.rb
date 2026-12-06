# frozen_string_literal: true

module Types
  # Where a card top-up stands. The wallet is credited only once the card
  # payment is captured.
  class TopupStatusEnum < BaseEnum
    graphql_name "TopupStatus"

    value "PENDING", "The card payment is in progress"
    value "SUCCEEDED", "The card was charged and the wallet credited"
    value "FAILED", "The card payment did not go through; the wallet is unchanged"
  end
end
