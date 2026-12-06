# frozen_string_literal: true

module Types
  # A completed payment, as the buyer sees it (no fee or journal).
  class PaymentType < BaseObject
    graphql_name "Payment"

    field :id, ID, null: false
    field :funding_kind, FundingKindEnum, null: false
    field :amount, MoneyType, null: false
  end
end
