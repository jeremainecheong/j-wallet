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
      # Seconds to wait before each new try.
      TRIES = [0, 0.1, 0.4].freeze

      def request_response(request: nil, call: nil, method: nil, **)
        waits = CoreStub.harmless_twice?(request, method&.name) ? TRIES.dup : []
        begin
          yield
        rescue Sequel::PoolTimeout => e
          unavailable!(method, e)
        rescue Sequel::DatabaseError => e
          raise unless Shared::Db.lost?(e)

          wait = waits.shift or unavailable!(method, e)
          sleep(wait)
          retry unless call&.cancelled?
          unavailable!(method, e)
        end
      end

      private

      def unavailable!(method, error)
        Telemetry.logger.warn(event: "database.unavailable", rpc: method&.name, error: error.class.name,
                              message: error.message.lines.first&.strip)
        raise GRPC::Unavailable.new("database unavailable, retry with the same idempotency key",
                                    { "error-code" => "database_unavailable" })
      end
    end
  end
end
