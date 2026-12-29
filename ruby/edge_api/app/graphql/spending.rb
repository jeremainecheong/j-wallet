# frozen_string_literal: true

# Spending and budgets, as calls to core's SpendingService.
module Spending
  V1 = Jwallet::Core::V1
  REFUSALS = { "resource_missing" => "NOT_FOUND", "too_many_budgets" => "TOO_MANY", "parameter_invalid" => "INVALID" }.freeze

  module_function

  def find(core, wallet_id:, time_zone:, months:, deadline:)
    core.spending.get_spending(V1::GetSpendingRequest.new(wallet_id:, time_zone:, months:), deadline:)
  end

  # [user error code, message] for a refusal; nil for what is not one.
  def refusal(error)
    reason = error.metadata.to_h["error-code"]
    REFUSALS.key?(reason) ? [REFUSALS.fetch(reason), error.details] : nil
  end
end
