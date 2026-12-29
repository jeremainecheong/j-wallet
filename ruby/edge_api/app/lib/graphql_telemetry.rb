# frozen_string_literal: true

# Tells the telemetry middleware what a GraphQL request was. Every one of them
# is "POST /graphql, 200", so without this a failing payment looks like a
# successful page load.
module GraphqlTelemetry
  # Error codes that mean J-Wallet failed the buyer, as opposed to refusing
  # them (insufficient funds, not signed in).
  OURS = %w[RETRY INTERNAL].freeze
  Telemetry = Jwallet::Telemetry::Rack

  module_function

  def describe(env, result)
    field = root_field(result.query)
    body = result.to_h
    env[Telemetry::OPERATION] = field || "invalid"
    env[Telemetry::OUTCOME] = outcome(body, field)
    env[Telemetry::IDS] = ids(field && body.dig("data", field))
  end

  # The first field asked for, by its schema name. Clients choose operation
  # names and aliases, so those never become a metric label.
  def root_field(query)
    operation = query&.selected_operation or return
    root = operation.operation_type == "mutation" ? Types::MutationType : Types::QueryType
    name = operation.selections.grep(GraphQL::Language::Nodes::Field).first&.name
    name if root.fields.key?(name)
  end

  def outcome(body, field)
    errors = Array(body["errors"])
    return "error" if errors.any? { |error| OURS.include?(error.dig("extensions", "code")) }
    return "rejected" if errors.any?

    payload = body.dig("data", field) if field
    refusals = payload.is_a?(Hash) ? Array(payload["errors"]) : []
    return "ok" if refusals.empty?

    refusals.any? { |refusal| OURS.include?(refusal["code"]) } ? "error" : "rejected"
  end

  def ids(payload)
    return {} unless payload.is_a?(Hash)

    { "order_id" => payload.dig("order", "id"), "attempt_id" => payload.dig("paymentAttempt", "id") }.compact
  end
end
