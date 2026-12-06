# frozen_string_literal: true

module Types
  # The split the buyer approved for an order, backed by a
  # Jwallet::Core::V1::FundingPlan. Execution carries out exactly this plan:
  # if the wallet no longer covers its leg, the plan fails rather than
  # charging the card more.
  class FundingPlanType < BaseObject
    graphql_name "FundingPlan"

    field :id, ID, null: false
    field :status, String, null: false, description: "APPROVED, EXECUTING, SUCCEEDED, FAILED or SUPERSEDED"
    field :wallet_amount, MoneyType, null: false
    field :card_amount, MoneyType, null: false
    field :failure_code, String

    def failure_code = object.failure_code.presence
  end
end
