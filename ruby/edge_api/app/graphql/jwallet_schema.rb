# frozen_string_literal: true

# The buyer-facing GraphQL API. Resolvers call core over gRPC and never touch
# the database; money is integer minor units end to end.
class JwalletSchema < GraphQL::Schema
  query Types::QueryType
  mutation Types::MutationType

  max_depth 10
  complexity_cost_calculation_mode :future
  max_complexity 200
  default_max_page_size 50

  # Core being down or slow is retryable for the client, not a crash.
  rescue_from(GRPC::Unavailable, GRPC::DeadlineExceeded, GRPC::Aborted) do |_error, _obj, _args, _ctx, _field|
    raise GraphQL::ExecutionError.new("J-Wallet is busy, please try again", extensions: { "code" => "RETRY" })
  end
end
