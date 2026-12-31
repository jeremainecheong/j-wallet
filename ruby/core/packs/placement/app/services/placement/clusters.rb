# frozen_string_literal: true

module Placement
  # The database clusters this process knows: its own, which it calls home, and others.
  #
  # Two settings, never both. SECOND_DATABASE_URL names one cluster beside home. With cells,
  # CELL is this process's own and CELL_DATABASES names all of them, the same for everybody:
  #
  #   CELL=a CELL_DATABASES="a=postgresql://... b=postgresql://... c=postgresql://..."
  #
  # A name is written into rows, so it stays with its cluster for good.
  module Clusters
    Cluster = Data.define(:name, :db, :url) do
      def home? = name == Clusters.own_name
      def mark = (Jwallet::Shared::Ids.mark(name) if Clusters.cells?)
    end
    HOME = "home"
    # The moment on a cluster's own clock, as changefeeds and reads of the past want it.
    NOW = Sequel.lit("cluster_logical_timestamp()::STRING")
    # Connections to each other cell, and how long to stand in line for one.
    ELSEWHERE = { connections: Integer(ENV.fetch("CELL_DB_POOL", "8")), wait: 1.0 }.freeze

    @lock = Mutex.new

    class << self
      # [Cluster], without home.
      def others
        @others || @lock.synchronize { @others ||= cells? ? other_cells : second }
      end

      attr_writer :others

      def cells? = !ENV["CELL"].to_s.empty?
      def own_name = cells? ? ENV.fetch("CELL") : HOME
      def alone? = others.empty?

      def own(home) = Cluster.new(name: own_name, db: home, url: ENV.fetch("DATABASE_URL", nil))
      def all(home) = [own(home), *others]

      def named(home, name)
        all(home).find { it.name == name } or raise InvalidRequest, "there is no cluster called #{name}"
      end

      # The cluster an id was made on, as far as the id says. nil when it does not.
      def made(home, id)
        mark = Jwallet::Shared::Ids.mark_of(id) if cells?
        mark && all(home).find { it.mark == mark }
      end

      # What the block says about each cluster that answers, and whether all did.
      def ask(clusters)
        silent = nil
        answers = clusters.filter_map do |cluster|
          yield(cluster)
        rescue Reach::Unreachable => e
          silent = e
          nil
        end
        [answers, silent]
      end

      private

      def second
        url = ENV["SECOND_DATABASE_URL"].to_s
        url.empty? ? [] : [reach("second", url, Jwallet::Core.db_connections, Float(ENV.fetch("CORE_DB_POOL_TIMEOUT", "4")))]
      end

      def other_cells
        urls = ENV.fetch("CELL_DATABASES").split.to_h { it.split("=", 2) }
        marks = urls.keys.to_h { [it, Jwallet::Shared::Ids.mark(it)] }
        raise ArgumentError, "CELL_DATABASES does not name #{own_name}" unless urls.key?(own_name)
        raise ArgumentError, "two cells have the same mark, rename one: #{marks}" if marks.values.uniq.size < marks.size

        urls.except(own_name).map { |name, url| reach(name, url, *ELSEWHERE.values) }
      end

      def reach(name, url, max_connections, pool_timeout)
        db = Jwallet::Shared::Db.connect(url, max_connections:, pool_timeout:, test: false, connect_sqls: [Reach::LET_GO])
        Cluster.new(name:, db: Reach.guard(db, name), url:)
      end
    end
  end
end
