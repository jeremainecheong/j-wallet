# frozen_string_literal: true

require "zeitwerk"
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

      # gRPC handler threads. The only concurrency setting: every handler
      # holds one connection for its whole transaction, so the database pool
      # is sized from it (plus one spare for health checks and scripts).
      def threads
        Integer(ENV.fetch("CORE_GRPC_THREADS", "10"))
      end

      # The process-wide Sequel database (thread-safe connection pool).
      def db
        @db ||= Jwallet::Shared::Db.connect(max_connections: threads + 1)
      end

      attr_writer :db
    end
  end
end

Jwallet::Core.loader
Funding.register_settlements!
