# frozen_string_literal: true

require "jwallet/telemetry"

module Jwallet
  module Core
    # Counts the groups that share a transaction (GroupCommit.observer).
    module GroupMetrics
      METRICS = Telemetry::Metrics

      module_function

      def group(name:, size:, limit:, seconds:)
        METRICS::GROUP_SIZE.observe(size, labels: { name: })
        METRICS::GROUP_SECONDS.observe(seconds, labels: { name: })
        METRICS::GROUP_LIMIT.set(limit, labels: { name: })
      end

      def split(error, name:, size:)
        METRICS::GROUP_SPLITS.increment(labels: { name: })
        Telemetry.logger.warn(event: "group.split", name:, size:, error: error.class.name, message: error.message.to_s[0, 300])
      end
    end
  end
end
