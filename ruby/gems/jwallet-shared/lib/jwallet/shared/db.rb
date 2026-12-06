# frozen_string_literal: true

require "pg"

module Jwallet
  module Shared
    # Runs a block in one SERIALIZABLE transaction and retries the whole block
    # when CockroachDB reports a retryable conflict (SQLSTATE 40001).
    #
    # The block must contain database work only: never call Stripe or any other
    # network service inside it, because it can run more than once.
    module Db
      RETRYABLE_SQLSTATE = "40001"

      class RetriesExhausted < StandardError; end

      module_function

      def connect(url = ENV.fetch("DATABASE_URL"))
        PG.connect(url)
      end

      def transaction(conn, max_attempts: 5, base_delay: 0.01, sleeper: ->(s) { sleep(s) })
        attempt = 0
        begin
          attempt += 1
          conn.exec("BEGIN")
          result = yield conn
          conn.exec("COMMIT")
          result
        rescue PG::Error => e
          safe_rollback(conn)
          raise unless retryable?(e)
          raise RetriesExhausted, "gave up after #{attempt} attempts: #{e.message}" if attempt >= max_attempts

          sleeper.call(backoff(attempt, base_delay))
          retry
        rescue StandardError
          safe_rollback(conn)
          raise
        end
      end

      def retryable?(error)
        error.respond_to?(:result) && error.result&.error_field(PG::Result::PG_DIAG_SQLSTATE) == RETRYABLE_SQLSTATE
      end

      # Exponential backoff with full jitter.
      def backoff(attempt, base_delay)
        rand * base_delay * (2**(attempt - 1))
      end

      def safe_rollback(conn)
        conn.exec("ROLLBACK")
      rescue PG::Error
        nil
      end
    end
  end
end
