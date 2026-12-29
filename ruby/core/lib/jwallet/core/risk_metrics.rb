# frozen_string_literal: true

require "jwallet/telemetry"

module Jwallet
  module Core
    # Counts fraud checks (Risk.observer).
    module RiskMetrics
      METRICS = Telemetry::Metrics

      module_function

      def checked(operation:, action:, degraded:, seconds:)
        METRICS::RISK_CHECKS.observe(seconds, labels: { operation:, action:, degraded: degraded.to_s })
      end

      def failed(error)
        Telemetry.logger.warn(event: "risk.check_failed", error: error.class.name, message: error.message.to_s[0, 300])
      end

      def unsaved(count) = METRICS::RISK_UNSAVED.increment(by: count)
    end
  end
end
