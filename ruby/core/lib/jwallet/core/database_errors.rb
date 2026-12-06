# frozen_string_literal: true

require "grpc"
require "sequel"

module Jwallet
  module Core
    # Turns a lost database connection into UNAVAILABLE, for every service.
    #
    # When CockroachDB restarts, each pooled connection fails once with
    # Sequel::DatabaseDisconnectError before Sequel drops it. Without this the
    # caller sees UNKNOWN and gives up, although the request is safe to retry:
    # the transaction either never committed or committed under its
    # idempotency key, so a retry with the same key returns the same answer.
    class DatabaseErrors < GRPC::ServerInterceptor
      ERRORS = [Sequel::DatabaseDisconnectError, Sequel::DatabaseConnectionError, Sequel::PoolTimeout].freeze

      def request_response(method: nil, **)
        yield
      rescue *ERRORS => e
        warn "database unavailable in #{method&.owner&.name}##{method&.name}: #{e.class}: #{e.message.lines.first&.strip}"
        raise GRPC::Unavailable.new("database unavailable, retry with the same idempotency key",
                                    { "error-code" => "database_unavailable" })
      end
    end
  end
end
