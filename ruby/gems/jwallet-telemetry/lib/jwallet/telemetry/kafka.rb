# frozen_string_literal: true

require "jwallet/telemetry"

module Jwallet
  module Telemetry
    # How far behind a Karafka consumer is, from librdkafka's own statistics.
    # The app must set "statistics.interval.ms".
    module Kafka
      STATISTICS_EVERY_MS = 5_000

      def self.watch(app)
        app.monitor.subscribe("statistics.emitted") { |event| record(event[:statistics]) }
      end

      def self.record(statistics)
        statistics.fetch("topics", {}).each do |topic, data|
          data.fetch("partitions", {}).each do |partition, stats|
            next if partition == "-1"

            Metrics::CONSUMER_LAG.set(lag(stats), labels: { topic:, partition: })
          end
        end
      end

      # Consumers come and go, and a partition goes from one to another. The one
      # that lost it must say 0, or its last number stands beside the new
      # owner's for as long as it runs. One that just got it has stored
      # nothing yet, so it goes by what the last owner committed.
      def self.lag(stats)
        return 0 unless stats.fetch("fetch_state", "active") == "active"

        [stats["consumer_lag_stored"], stats["consumer_lag"]].compact.find { !it.negative? } || 0
      end
    end
  end
end
