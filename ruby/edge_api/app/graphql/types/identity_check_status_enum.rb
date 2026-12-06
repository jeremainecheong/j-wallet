# frozen_string_literal: true

module Types
  # Where one identity check stands.
  class IdentityCheckStatusEnum < BaseEnum
    graphql_name "IdentityCheckStatus"

    value "PENDING", "Waiting for the buyer to start"
    value "PROCESSING", "Stripe is checking the document"
    value "REQUIRES_INPUT", "The check failed; the buyer can try again"
    value "VERIFIED", "The check passed"
    value "CANCELED", "The check was cancelled"
  end
end
