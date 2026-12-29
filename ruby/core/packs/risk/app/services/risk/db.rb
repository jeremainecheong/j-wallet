# frozen_string_literal: true

module Risk
  # The checks' own few database connections, apart from the ones that move
  # money. A slow check runs into these limits and is given up on; it can
  # never use up the connections payments need, or hold a payment's locks.
  module Db
    STATEMENT_TIMEOUT_MS = Integer(ENV.fetch("RISK_STATEMENT_TIMEOUT_MS", "150"))
    POOL_TIMEOUT = Float(ENV.fetch("RISK_POOL_TIMEOUT", "0.2"))

    @lock = Mutex.new

    class << self
      def connection
        @connection || @lock.synchronize { @connection ||= connect }
      end

      attr_writer :connection

      private

      def connect
        Jwallet::Shared::Db.connect(max_connections: Integer(ENV.fetch("RISK_DB_POOL", "8")), pool_timeout: POOL_TIMEOUT,
                                    driver_options: { options: "-c statement_timeout=#{STATEMENT_TIMEOUT_MS}" })
      end
    end
  end
end
