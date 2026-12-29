# frozen_string_literal: true

# Savings pots and round-ups, as calls to core's SavingsService.
module Savings
  V1 = Jwallet::Core::V1
  # Core's error-code trailer => user error code. Core's message is written
  # for the person who will read it.
  REFUSALS = {
    "pot_closed" => "NOT_FOUND",
    "resource_missing" => "NOT_FOUND",
    "too_many_pots" => "TOO_MANY",
    "parameter_invalid" => "INVALID",
    "idempotency_key_reused" => "INVALID"
  }.freeze

  module_function

  def all(core, wallet_id:, deadline:)
    core.savings.list_pots(V1::ListPotsRequest.new(wallet_id:), deadline:)
  end

  # The pot, or nil when this wallet has none with that id.
  def pot(core, wallet_id:, pot_id:, deadline:)
    page(core, wallet_id:, pot_id:, first: 1, after: nil, deadline:).pot
  rescue GRPC::NotFound
    nil
  end

  def page(core, wallet_id:, pot_id:, first:, after:, deadline:)
    raise GraphQL::ExecutionError, "first must be between 1 and 100" unless first.between?(1, 100)

    core.savings.get_pot(V1::GetPotRequest.new(wallet_id:, pot_id:, limit: first, cursor: after.to_s), deadline:)
  rescue GRPC::InvalidArgument
    raise GraphQL::ExecutionError, "after is not a cursor from this list"
  end

  # [user error code, message] for a refusal; nil for what is not one.
  def refusal(error)
    reason = error.metadata.to_h["error-code"]
    return ["INSUFFICIENT_FUNDS", "There is not enough money for that"] if reason == "insufficient_funds"

    REFUSALS.key?(reason) ? [REFUSALS.fetch(reason), error.details] : nil
  end
end
