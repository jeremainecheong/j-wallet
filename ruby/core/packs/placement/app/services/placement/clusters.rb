# frozen_string_literal: true

module Placement
  # The database clusters this process knows. SECOND_DATABASE_URL names the
  # one beside home.
  module Clusters
    Cluster = Data.define(:name, :db, :url) do
      def home? = name == HOME
    end
    HOME = "home"
    # The moment on a cluster's own clock, as changefeeds and reads of the past want it.
    NOW = Sequel.lit("cluster_logical_timestamp()::STRING")

    @lock = Mutex.new

    class << self
      # [Cluster], without home.
      def others
        @others || @lock.synchronize { @others ||= from_env }
      end

      attr_writer :others

      def alone? = others.empty?

      def all(home) = [Cluster.new(name: HOME, db: home, url: ENV.fetch("DATABASE_URL", nil)), *others]

      def named(home, name)
        all(home).find { it.name == name } or raise InvalidRequest, "there is no cluster called #{name}"
      end

      private

      def from_env
        url = ENV["SECOND_DATABASE_URL"].to_s
        return [] if url.empty?

        db = Jwallet::Shared::Db.connect(url, max_connections: Jwallet::Core.db_connections,
                                              pool_timeout: Float(ENV.fetch("CORE_DB_POOL_TIMEOUT", "4")))
        [Cluster.new(name: "second", db:, url:)]
      end
    end
  end
end
