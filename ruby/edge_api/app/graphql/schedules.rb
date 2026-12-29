# frozen_string_literal: true

# Planned payments, as calls to core's SchedulesService.
module Schedules
  V1 = Jwallet::Core::V1
  REFUSALS = {
    "resource_missing" => "NOT_FOUND",
    "too_many_schedules" => "TOO_MANY",
    "parameter_invalid" => "INVALID",
    "idempotency_key_reused" => "INVALID"
  }.freeze

  module_function

  def all(core, wallet_id:, deadline:)
    core.schedules.list_schedules(V1::ListSchedulesRequest.new(wallet_id:), deadline:).schedules
  end

  # [user error code, message] for a refusal; nil for what is not one.
  def refusal(error)
    reason = error.metadata.to_h["error-code"]
    REFUSALS.key?(reason) ? [REFUSALS.fetch(reason), error.details] : nil
  end
end
