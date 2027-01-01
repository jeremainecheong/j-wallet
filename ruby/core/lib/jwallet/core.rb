# frozen_string_literal: true

require "tzinfo"
require "zeitwerk"
require "jwallet/mailer"
require "jwallet/policy"
require "jwallet/shared"

module Jwallet
  # Core is the single writer of money tables. Its domain code lives in packs/:
  # each pack's app/public folder is its API for other packs, and app/services
  # holds its internals (packwerk enforces both, see packwerk.yml).
  module Core
    ROOT = File.expand_path("../..", __dir__)

    class << self
      def loader
        @loader ||= Zeitwerk::Loader.new.tap do |loader|
          Dir[File.join(ROOT, "packs/*/app/{public,services}")].each { |dir| loader.push_dir(dir) }
          loader.setup
        end
      end

      # gRPC handler threads. The Ruby gRPC server has no request queue: when
      # every handler thread is busy it answers RESOURCE_EXHAUSTED at once,
      # and under load the clients' retries then crowd out real work. So
      # keep many cheap handler threads, and bound the work that matters with
      # the database pool below: a handler waits up to CORE_DB_POOL_TIMEOUT
      # seconds for a connection, in line, instead of being turned away. The
      # wait stays under callers' usual 5 s deadline, so a request nobody is
      # waiting for anymore is dropped (UNAVAILABLE) rather than run.
      def threads
        Integer(ENV.fetch("CORE_GRPC_THREADS", "256"))
      end

      # Concurrent transactions: what CockroachDB is asked to run at once.
      # More than it has cores to run them only adds queueing inside it.
      def db_connections
        Integer(ENV.fetch("CORE_DB_POOL", "16"))
      end

      # The process-wide Sequel database (thread-safe connection pool).
      def db
        @db ||= Jwallet::Shared::Db.connect(max_connections: db_connections,
                                            pool_timeout: Float(ENV.fetch("CORE_DB_POOL_TIMEOUT", "4")))
      end

      attr_writer :db
    end
  end
end

Jwallet::Core.loader
Payments.register!
Funding.register_settlements!
Subscriptions.register!
