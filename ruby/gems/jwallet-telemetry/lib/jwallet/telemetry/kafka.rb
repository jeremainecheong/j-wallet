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
            lag = stats["consumer_lag_stored"] || stats["consumer_lag"]
            next if partition == "-1" || lag.nil? || lag.negative?

            Metrics::CONSUMER_LAG.set(lag, labels: { topic:, partition: })
          end
        end
      end
    end
  end
end
