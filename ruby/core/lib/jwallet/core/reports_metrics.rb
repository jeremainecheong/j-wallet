# frozen_string_literal: true

require "jwallet/telemetry"

module Jwallet
  module Core
    # Counts where reports came from (Reports::Analytics.observer).
    module ReportsMetrics
      module_function

      def answered(source, reason = "") = Telemetry::Metrics::REPORTS_ANSWERED.increment(labels: { source:, reason: })
    end
  end
end
