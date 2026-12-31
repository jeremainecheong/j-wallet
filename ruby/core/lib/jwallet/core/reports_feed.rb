# frozen_string_literal: true

require "jwallet/telemetry/database"

module Jwallet
  module Core
    # The process that fills ClickHouse: one thread follows the ledger, two
    # bring in the past of shops, one compares the two.
    class ReportsFeed
      Analytics = ::Reports::Analytics
      METRICS = Telemetry::Metrics
      # People paying come first. On a busy database this gets next to nothing done, so shops whose owners read
      # their reports are loaded at the usual priority, and only the others wait.
      BACKGROUND = ["SET default_transaction_quality_of_service = background"].freeze
      PAUSE = { load: 3, load_others: 30, check: 30 }.freeze
      # A shop that differs again and again is left to CockroachDB until somebody has looked (or this process starts again).
      MOST_REPAIRS = 3

      def initialize
        Telemetry.setup("core-reports-feed")
        @log = Telemetry.logger
        @repairs = Hash.new(0)
      end

      def run(args)
        client = Analytics::Client.from_env
        trap_signals
        return idle unless client

        @feed = Analytics::Feed.new(connect, client:, brokers: ENV.fetch("KAFKA_BROKERS", "localhost:9092"), log: @log,
                                             on_progress: method(:progress))
        return puts("started epoch #{@feed.start_over(args[1].to_s)}") if args.first == "start-over"

        Telemetry::Database.install!
        Telemetry::Health.watch_loop("reports-feed", max_age: 120)
        Thread.new { forever(:load) { load(client, read: true) } }
        Thread.new { forever(:load_others) { load(client, read: false) } }
        Thread.new { forever(:check) { check(client) } }
        forever(:follow) { @feed.run }
      end

      private

      def trap_signals
        %w[INT TERM].each do |signal|
          trap(signal) do
            @stop = true
            @feed&.stop
          end
        end
      end

      def idle
        @log.info(event: "reports_feed.off", message: "CLICKHOUSE_URL is not set")
        Telemetry::Health.watch_loop("reports-feed", max_age: 120)
        sleep(1) && METRICS.beat("reports-feed") until @stop
      end

      # Whatever goes wrong, a new start reads again what was not written down.
      def forever(name)
        until @stop
          begin
            yield
            METRICS.beat("reports-feed") if name == :follow
          rescue StandardError => e
            @log.error(event: "reports_feed.failed", step: name, error: e.class.name, message: e.message[0, 500], retry_in: 5)
          end
          rest(PAUSE.fetch(name, 5))
        end
      end

      def rest(seconds) = (seconds * 5).times { @stop ? break : sleep(0.2) }

      def progress(moment)
        METRICS.beat("reports-feed")
        METRICS::REPORTS_FEED_MOMENT.set(moment / 1e9)
      end

      def load(client, read:)
        db = Thread.current[:db] ||= connect(max_connections: threads + 1, connect_sqls: read ? [] : BACKGROUND)
        given_up = @repairs.select { |_, times| times >= MOST_REPAIRS }.keys
        loader = Analytics::Loader.new(db, client:, log: @log, read:, stop: -> { @stop })
        loaded = 0
        while (done = loader.call(threads:, skip: given_up)).positive?
          loaded += done
        end
        @log.info(event: "reports_feed.loaded", shops: loaded) if loaded.positive?
      end

      def check(client)
        @checks ||= connect(connect_sqls: BACKGROUND)
        Analytics::Audit.new(@checks, client:, log: @log).call.each do |merchant_id|
          METRICS::REPORTS_FEED_DIFFERENCES.increment
          @repairs[merchant_id] += 1
        end
      end

      def threads = Integer(ENV.fetch("REPORTS_LOADERS", "1"))
      def connect(max_connections: 2, **) = Jwallet::Shared::Db.connect(max_connections:, **)
    end
  end
end
