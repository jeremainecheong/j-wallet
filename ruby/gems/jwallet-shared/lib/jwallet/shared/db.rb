# frozen_string_literal: true

require "sequel"
require_relative "db_login"
require_relative "planned_once"

module Jwallet
  module Shared
    # Database access for the Ruby services, through Sequel.
    #
    # CockroachDB runs every transaction SERIALIZABLE and reports a conflict as
    # SQLSTATE 40001, which Sequel raises as Sequel::SerializationFailure. The
    # whole transaction must then run again, so the block passed to
    # Db.transaction must contain database work only: never call Stripe or any
    # other network service inside it, because it can run more than once.
    module Db
      class RetriesExhausted < StandardError; end

      LOST = [Sequel::DatabaseDisconnectError, Sequel::DatabaseConnectionError].freeze
      # A server that leaves a cluster may keep the connection open to say so:
      # it is shutting down, or lost sight of whether the transaction committed.
      LOST_STATES = %w[57P01 40003].freeze
      # A server whose clock is wrong is not believed by the others, until it notices and stops itself.
      # CockroachDB has no code of its own for that. Found by `make torture` (docs/correctness.md).
      WRONG_CLOCK = /remote wall time is too far ahead/

      # Sees every transaction without changing it; jwallet-telemetry sets one
      # to trace transactions and count retries. It must answer transaction
      # (yields), retried(attempt) and exhausted.
      module NoObserver
        module_function

        def transaction = yield
        def retried(_attempt) = nil
        def exhausted = nil
      end

      class << self
        attr_writer :observer

        def observer = @observer || NoObserver
      end

      module_function

      # Whether the server went away or cannot be trusted, rather than refused what it was asked.
      def lost?(error)
        return true if LOST.any? { error.is_a?(it) } || WRONG_CLOCK.match?(error.message)
        return false unless error.is_a?(Sequel::DatabaseError)

        cause = error.wrapped_exception
        LOST_STATES.include?((cause.result&.error_field(PG::Result::PG_DIAG_SQLSTATE) if cause.respond_to?(:result)))
      end

      # Settings applied to every new connection, so no session can quietly
      # run with weaker guarantees than the code assumes:
      # - SERIALIZABLE isolation. CockroachDB also offers READ COMMITTED, under
      #   which a check-then-write (read a wallet's status, then move money)
      #   becomes a real time-of-check/time-of-use race.
      # - Shared locks honoured under SERIALIZABLE. CockroachDB otherwise
      #   treats SELECT ... FOR SHARE as a no-op at this isolation level.
      # - A transaction that asks nothing for five seconds is ended. Ours never
      #   pause that long, so its process hangs, and would keep everybody else
      #   from the rows it has locked for as long as it does. Found by
      #   `make regions-torture`. A process that wakes up finds its connection
      #   gone (lost?) and the call runs again under its key.
      SESSION_SETTINGS = [
        "SET idle_in_transaction_session_timeout = '5s'",
        "SET default_transaction_isolation = 'serializable'",
        "SET enable_shared_locking_for_serializable = on"
      ].freeze

      # Where one server of several may be gone: give up on it in seconds, start
      # at a random one so the connections spread out, and notice a machine
      # that vanished without closing its connections.
      LIBPQ = { connect_timeout: 3, load_balance_hosts: "random", keepalives_idle: 2, keepalives_interval: 1,
                keepalives_count: 2, tcp_user_timeout: 3_000 }.freeze

      # Connects with a pool sized for a threaded server. Sequel checks a
      # connection out per thread for the length of a transaction.
      #
      # A connection idle for more than validate_after seconds is checked
      # before use, so a pool left idle across a database restart reconnects
      # instead of failing the next request on each dead connection.
      #
      # The URL may name several servers, as libpq has it:
      # postgresql://user@db-0:26257,db-1:26257,db-2:26257/jwallet
      # Where there is a Vault, the user comes from there (DbLogin) and the one in the URL is not used, unless the
      # URL has a password of its own: then it is for another database.
      def connect(url = ENV.fetch("DATABASE_URL"), max_connections: Integer(ENV.fetch("DB_POOL", "10")),
                  validate_after: Integer(ENV.fetch("DB_VALIDATE_AFTER_SECONDS", "5")), **)
        login = DbLogin.of_process unless url.match?(%r{\A\w+://[^/@]*:[^/@]+@})
        url, hosts = servers(url)
        db = Sequel.connect(url, max_connections:, driver_options: LIBPQ.merge(hosts),
                                 **DbLogin.options(login) { |conn| get_ready(conn) }, **)
        db.extension(:connection_validator)
        db.pool.connection_validation_timeout = validate_after
        DbLogin.watch(db, login)
        db.add_conversion_proc(TIMESTAMPTZ) { |text| time(text) || db.to_application_timestamp(text) }
        db
      end

      def get_ready(conn)
        SESSION_SETTINGS.each { |sql| conn.exec(sql) }
        conn.extend(PlannedOnce) if ENV["PLANNED_ONCE"] != "0"
      end

      TIMESTAMPTZ = 1184
      IN_UTC = /\A\d{4}-\d\d-\d\d \d\d:\d\d:\d\d(?:\.\d+)?\+00\z/

      # A time as CockroachDB writes it, about ten times faster than Time.parse,
      # which took a tenth of core's CPU. nil for anything unusual.
      def time(text) = (Time.new("#{text}:00") if IN_UTC.match?(text))

      # [a URL with one server, which is all Sequel can read, {host:, port:} for libpq]
      def servers(url)
        list = url[%r{\A\w+://(?:[^@/]*@)?([^/?]*,[^/?]*)}, 1] or return [url, {}]
        names, ports = list.split(",").map { |server| server.split(":").then { |name, port| [name, port || 5432] } }.transpose
        [url.sub(list, list[/[^,]+/]), { host: names.join(","), port: ports.join(",") }]
      end

      # Runs the block in one transaction and retries the whole block, with
      # jittered exponential backoff, when CockroachDB reports a conflict. It
      # must be the outermost transaction: a retry inside an enclosing
      # transaction cannot work, because the enclosing one is already aborted.
      def transaction(db, **)
        retrying(db, **) { db.transaction { yield db } }
      end

      # The same retries for a block that is a single statement. CockroachDB
      # runs a lone statement as its own transaction, so it is just as atomic
      # as Db.transaction and saves the round trips for BEGIN and COMMIT.
      def retrying(db, max_attempts: 5, base_delay: 0.01, sleeper: ->(s) { sleep(s) })
        raise ArgumentError, "Db.transaction must be the outermost transaction" if db.in_transaction?

        Db.observer.transaction do
          with_retries(max_attempts, base_delay, sleeper) { yield db }
        end
      end

      def with_retries(max_attempts, base_delay, sleeper)
        attempt = 0
        begin
          attempt += 1
          yield
        rescue Sequel::SerializationFailure => e
          if attempt >= max_attempts
            Db.observer.exhausted
            raise RetriesExhausted, "gave up after #{attempt} attempts: #{e.message}"
          end

          Db.observer.retried(attempt)
          sleeper.call(backoff(attempt, base_delay))
          retry
        end
      end

      # Raises unless the caller is inside a transaction. Use it in code that
      # must commit or roll back together with its caller's work.
      def require_transaction!(db)
        raise ArgumentError, "must be called inside Db.transaction" unless db.in_transaction?
      end

      # Exponential backoff with full jitter.
      def backoff(attempt, base_delay)
        rand * base_delay * (2**(attempt - 1))
      end
    end
  end
end
