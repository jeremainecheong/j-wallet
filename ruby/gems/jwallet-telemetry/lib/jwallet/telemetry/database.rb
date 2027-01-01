# frozen_string_literal: true

require "jwallet/shared"
require "jwallet/telemetry"

module Jwallet
  module Telemetry
    # Observes Jwallet::Shared::Db: one span per transaction (its retries are
    # events on it) and pool gauges. Single statements are not traced: that
    # would multiply the spans of every payment, and CockroachDB's own console
    # already ranks statements.
    module Database
      # Hears of the logins that this process gets from Vault.
      module Login
        module_function

        def replaced(login)
          Metrics::DB_LOGIN_EXPIRES.set(login.expires_at.to_i)
          Telemetry.logger.info(event: "db_login.replaced", user: login.user, expires_at: login.expires_at.utc.iso8601)
        end

        def failed(error)
          Metrics::DB_LOGIN_FAILURES.increment
          Telemetry.logger.warn(event: "db_login.failed", error: error.class.name, message: error.message)
        end
      end

      class << self
        def install!
          Jwallet::Shared::Db.observer = self
          Jwallet::Shared::DbLogin.listener = Login
          Jwallet::Shared::Outbox.trace_context = -> { Tracing.traceparent }
          Jwallet::Shared::Outbox.on_held = method(:event_held)
        end

        def event_held(topic:, event_type:, problems:)
          Metrics::EVENTS_HELD.increment(labels: { event_type: })
          Telemetry.logger.error(event: "outbox.event_held", topic:, event_type:, problems: problems.join("; "))
        end

        def transaction(&)
          return yield unless OpenTelemetry::Trace.current_span.recording?

          Tracing.in_span("db transaction", kind: :client, attributes: { "db.system.name" => "cockroachdb" }, &)
        end

        def retried(attempt)
          Metrics::DB_RETRIES.increment
          OpenTelemetry::Trace.current_span.add_event("serialization conflict, retrying", attributes: { "attempt" => attempt })
        end

        def exhausted = Metrics::DB_EXHAUSTED.increment

        # Gauges for a Sequel connection pool, and a readiness check that uses it.
        def watch(database)
          size = gauge(:jwallet_db_pool_size, "Connections open to CockroachDB")
          max = gauge(:jwallet_db_pool_max, "Most connections the pool may open")
          waiting = gauge(:jwallet_db_pool_waiting, "Threads waiting for a connection")
          Metrics.on_scrape do
            size.set(database.pool.size)
            max.set(database.pool.max_size)
            waiting.set(database.pool.num_waiting) if database.pool.respond_to?(:num_waiting)
          end
          Health.check("database") { database.get(1) == 1 }
          database
        end

        private

        def gauge(name, docstring)
          Metrics::REGISTRY.get(name) ||
            Metrics::REGISTRY.gauge(name, docstring:, store_settings: Metrics::SHARED ? { aggregation: :sum } : {})
        end
      end
    end
  end
end
