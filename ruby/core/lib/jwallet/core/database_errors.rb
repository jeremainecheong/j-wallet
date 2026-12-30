# frozen_string_literal: true

require "grpc"
require "pg"
require "sequel"
require "jwallet/core_stub"
require "jwallet/telemetry"

module Jwallet
  module Core
    # Carries requests across a lost database connection, for every service.
    #
    # When a CockroachDB server goes away, each pooled connection to it fails
    # once with Sequel::DatabaseDisconnectError before Sequel drops it. A call
    # that is safe to repeat is simply run again on the next connection: the
    # transaction either never committed or committed under its idempotency
    # key, so a second run gives the same answer. Callers cannot do this for
    # us, because gRPC sends a call again only when it had no answer at all.
    #
    # What still fails, or may not be repeated, ends as UNAVAILABLE. Without
    # that the caller would see UNKNOWN and give up, although a retry with the
    # same key is safe.
    class DatabaseErrors < GRPC::ServerInterceptor
      LOST = [Sequel::DatabaseDisconnectError, Sequel::DatabaseConnectionError].freeze
      # A server that leaves a cluster may keep the connection open to say so:
      # it is shutting down, or lost sight of whether the transaction committed.
      STATES = %w[57P01 40003].freeze
      # A server whose clock is wrong is not believed by the others, until it notices and stops itself.
      # CockroachDB has no code of its own for that. Found by `make torture` (docs/correctness.md).
      WRONG_CLOCK = /remote wall time is too far ahead/
      # Seconds to wait before each new try.
      TRIES = [0, 0.1, 0.4].freeze

      def request_response(request: nil, call: nil, method: nil, **)
        waits = CoreStub.harmless_twice?(request, method&.name) ? TRIES.dup : []
        begin
          yield
        rescue Sequel::PoolTimeout => e
          unavailable!(method, e)
        rescue Sequel::DatabaseError => e
          raise unless lost?(e)

          wait = waits.shift or unavailable!(method, e)
          sleep(wait)
          retry unless call&.cancelled?
          unavailable!(method, e)
        end
      end

      private

      def lost?(error)
        LOST.any? { error.is_a?(it) } || STATES.include?(sqlstate(error.wrapped_exception)) || WRONG_CLOCK.match?(error.message)
      end

      def sqlstate(error) = (error.result&.error_field(PG::Result::PG_DIAG_SQLSTATE) if error.respond_to?(:result))

      def unavailable!(method, error)
        Telemetry.logger.warn(event: "database.unavailable", rpc: method&.name, error: error.class.name,
                              message: error.message.lines.first&.strip)
        raise GRPC::Unavailable.new("database unavailable, retry with the same idempotency key",
                                    { "error-code" => "database_unavailable" })
      end
    end
  end
end
