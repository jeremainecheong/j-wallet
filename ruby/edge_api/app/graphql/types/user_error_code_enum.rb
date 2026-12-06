# frozen_string_literal: true

module Types
  # Codes for expected refusals in mutation payloads.
  class UserErrorCodeEnum < BaseEnum
    graphql_name "UserErrorCode"

    value "INSUFFICIENT_FUNDS", "The wallet balance does not cover the order"
    value "NOT_PAYABLE", "The order is already paid, cancelled or not payable this way"
    value "NOT_FOUND", "No such order"
    value "INVALID", "The request was malformed, or the idempotency key was reused for another request"
    value "UNSUPPORTED", "This funding kind is not available yet"
    value "RETRY", "The outcome is unknown; retry with the same idempotency key"
  end
end
