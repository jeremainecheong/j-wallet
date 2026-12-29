# frozen_string_literal: true

module Types
  # Mirrors jwallet.core.v1.MoneyRequestStatus.
  class MoneyRequestStatusEnum < BaseEnum
    graphql_name "MoneyRequestStatus"

    value "OPEN", "Waiting to be paid", value: :MONEY_REQUEST_STATUS_OPEN
    value "PAID", "Paid from the person's wallet", value: :MONEY_REQUEST_STATUS_PAID
    value "DECLINED", "The person said no", value: :MONEY_REQUEST_STATUS_DECLINED
    value "CANCELED", "The asker took it back", value: :MONEY_REQUEST_STATUS_CANCELED
    value "SETTLED", "Paid another way, says the asker", value: :MONEY_REQUEST_STATUS_SETTLED
    value "EXPIRED", "Not paid within 14 days", value: :MONEY_REQUEST_STATUS_EXPIRED
  end
end
