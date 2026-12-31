# frozen_string_literal: true

require "grpc"
require "jwallet/telemetry"
require_relative "../core"

module Jwallet
  module Core
    # Tells Features::Watch how each request ended, and counts what it says
    # (Features.observer). An unexpected error is one no service has a status
    # for. Refusals have one, and so do a database that is away and a queue
    # that is full: turning a feature off would help with neither. Nor would it
    # when many change the same rows at once.
    class FeatureWatch < GRPC::ServerInterceptor
      METRICS = Telemetry::Metrics
      FORESEEN = ->(error) { error.is_a?(GRPC::BadStatus) && !error.is_a?(GRPC::Unknown) && !error.is_a?(GRPC::Internal) }
      UNFORESEEN = ->(error) { !FORESEEN.call(error) && !error.is_a?(Sequel::SerializationFailure) }

      # A switch that never turned itself off must still be visible as zero, so
      # that the alert sees the very first time.
      def initialize
        super
        ::Features::Catalog::ALL.map(&:key).product(%w[shop everyone]) do |feature, scope|
          METRICS::FEATURE_STOPS.increment(by: 0, labels: { feature:, scope: })
        end
      end

      def request_response(**, &) = ::Features::Watch.request(failure: UNFORESEEN, &)

      # Features.observer
      module Observer
        module_function

        def used(key, failed:)
          METRICS::FEATURE_REQUESTS.increment(labels: { feature: key, outcome: failed ? "failed" : "ok" })
        end

        def stopped(key, merchant_id:)
          METRICS::FEATURE_STOPS.increment(labels: { feature: key, scope: merchant_id ? "shop" : "everyone" })
          Telemetry.logger.error(event: "feature.stopped_by_itself", feature: key, merchant_id:)
        end

        def failed(error)
          Telemetry.logger.warn(event: "features.trouble", error: error.class.name, message: error.message.to_s[0, 300])
        end

        def read = METRICS::FEATURES_READ.set(Time.now.to_i)
      end
    end
  end
end
