# frozen_string_literal: true

module Types
  # Mirrors jwallet.core.v1.TillSaleStatus.
  class TillSaleStatusEnum < BaseEnum
    graphql_name "TillSaleStatus"

    value "WAITING", "Nobody has opened it yet", value: :TILL_SALE_STATUS_WAITING
    value "OPENED", "It can be paid", value: :TILL_SALE_STATUS_OPENED
    value "PAYING", "A card is being charged", value: :TILL_SALE_STATUS_PAYING
    value "PAID", "It is paid", value: :TILL_SALE_STATUS_PAID
    value "CANCELLED", "The shop cancelled it", value: :TILL_SALE_STATUS_CANCELLED
    value "EXPIRED", "Nobody paid in time", value: :TILL_SALE_STATUS_EXPIRED
  end
end
