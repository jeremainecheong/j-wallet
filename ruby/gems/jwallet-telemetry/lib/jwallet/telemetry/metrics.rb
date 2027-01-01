# frozen_string_literal: true

require "fileutils"
require "prometheus/client"
require "prometheus/client/data_stores/direct_file_store"
require "prometheus/client/formats/text"

module Jwallet
  module Telemetry
    # Every metric the Ruby services export, in one place. Label values must
    # come from code (routes, RPC names, status codes), never from callers or
    # ids: each new value is a new time series.
    module Metrics
      # Forked servers (Puma with WEB_CONCURRENCY > 1) each count their own
      # requests; files in METRICS_DIR let any one of them report the total.
      if (dir = ENV.fetch("METRICS_DIR", nil)) && !dir.empty?
        FileUtils.mkdir_p(dir)
        Prometheus::Client.config.data_store = Prometheus::Client::DataStores::DirectFileStore.new(dir:)
        SHARED = true
      else
        SHARED = false
      end

      REGISTRY = Prometheus::Client::Registry.new
      LATENCY = [0.005, 0.01, 0.025, 0.05, 0.1, 0.25, 0.5, 1, 2, 5, 10].freeze

      HTTP = REGISTRY.histogram(
        :jwallet_http_request_duration_seconds, buckets: LATENCY, labels: %i[method route outcome],
                                                docstring: "HTTP requests. outcome: ok, rejected (by us) or error (our fault)"
      )
      GRPC_SERVER = REGISTRY.histogram(
        :jwallet_grpc_server_duration_seconds, buckets: LATENCY, labels: %i[rpc code],
                                               docstring: "gRPC calls handled, by method and status code"
      )
      GRPC_CLIENT = REGISTRY.histogram(
        :jwallet_grpc_client_duration_seconds, buckets: LATENCY, labels: %i[rpc code],
                                               docstring: "gRPC calls made, by method and status code"
      )
      DB_RETRIES = REGISTRY.counter(
        :jwallet_db_transaction_retries_total, docstring: "Transactions run again after a serialization conflict"
      )
      DB_EXHAUSTED = REGISTRY.counter(
        :jwallet_db_transaction_retries_exhausted_total, docstring: "Transactions given up on after repeated conflicts"
      )
      DB_LOGIN_EXPIRES = REGISTRY.gauge(
        :jwallet_db_login_expires_timestamp_seconds, docstring: "When the database login from Vault runs out",
                                                     store_settings: SHARED ? { aggregation: :min } : {}
      )
      DB_LOGIN_FAILURES = REGISTRY.counter(
        :jwallet_db_login_failures_total, docstring: "Tries to replace the database login that failed"
      )
      STRIPE = REGISTRY.histogram(
        :jwallet_stripe_request_duration_seconds, buckets: LATENCY + [30], labels: %i[operation outcome],
                                                  docstring: "Calls to Stripe. outcome: ok, declined, transient or refused"
      )
      STRIPE_WEBHOOKS = REGISTRY.counter(
        :jwallet_stripe_webhooks_total, labels: %i[outcome],
                                        docstring: "Stripe events received: accepted, duplicate, rejected or not_dispatched"
      )
      WEBHOOK_ATTEMPTS = REGISTRY.histogram(
        :jwallet_merchant_webhook_attempt_duration_seconds, buckets: LATENCY, labels: %i[outcome],
                                                            docstring: "Webhook requests to merchants, by outcome"
      )
      CONSUMER_LAG = REGISTRY.gauge(
        :jwallet_kafka_consumer_lag, labels: %i[topic partition], docstring: "Messages this consumer has not processed yet",
                                     store_settings: SHARED ? { aggregation: :max } : {}
      )
      LOOP_LAST_SUCCESS = REGISTRY.gauge(
        :jwallet_loop_last_success_timestamp_seconds, labels: %i[loop], docstring: "When a background loop last finished a pass",
                                                      store_settings: SHARED ? { aggregation: :max } : {}
      )
      TURNED_AWAY = REGISTRY.counter(
        :jwallet_requests_turned_away_total, labels: %i[kind],
                                             docstring: "Requests refused because too many waited: look, checkout or act (pay)"
      )
      RISK_CHECKS = REGISTRY.histogram(
        :jwallet_risk_check_duration_seconds, buckets: LATENCY, labels: %i[operation action degraded],
                                              docstring: "Fraud checks: what they said, and whether they had to guess (degraded)"
      )
      RISK_UNSAVED = REGISTRY.counter(:jwallet_risk_unsaved_total, docstring: "Fraud checks that could not be kept for later")
      RISK_FINDINGS = REGISTRY.counter(
        :jwallet_risk_findings_total, labels: %i[pattern], docstring: "Fraud patterns across payments heard of from Flink"
      )
      LEDGER_LOG_SEALED = REGISTRY.counter(:jwallet_ledger_log_sealed_total, docstring: "Journals sealed into the ledger log")
      REPORTS_FEED_MOMENT = REGISTRY.gauge(
        :jwallet_reports_feed_moment_seconds, docstring: "Everything committed up to this time is in ClickHouse",
                                              store_settings: SHARED ? { aggregation: :max } : {}
      )
      REPORTS_FEED_DIFFERENCES = REGISTRY.counter(
        :jwallet_reports_feed_differences_total, docstring: "Shops whose rows in ClickHouse were not what the ledger says"
      )
      REPORTS_ANSWERED = REGISTRY.counter(
        :jwallet_reports_answered_total, labels: %i[source reason],
                                         docstring: "Reports by where they came from: clickhouse, or ledger and why"
      )
      EVENTS_HELD = REGISTRY.counter(
        :jwallet_events_held_total, labels: %i[event_type],
                                    docstring: "Events kept from Kafka because they did not fit their schema"
      )
      CORE_TURNED_AWAY = REGISTRY.counter(
        :jwallet_core_turned_away_total, labels: %i[rpc mode],
                                         docstring: "Lists and reports refused to keep threads for payments"
      )
      GROUP_SIZE = REGISTRY.histogram(
        :jwallet_group_size, buckets: [1, 2, 4, 8, 16, 32, 64, 128, 256], labels: %i[name],
                             docstring: "Requests that shared one transaction: payments or orders"
      )
      GROUP_SECONDS = REGISTRY.histogram(
        :jwallet_group_duration_seconds, buckets: LATENCY, labels: %i[name], docstring: "Time a group's work took"
      )
      GROUP_LIMIT = REGISTRY.gauge(
        :jwallet_group_limit, labels: %i[name], docstring: "The largest the next group may be",
                              store_settings: SHARED ? { aggregation: :max } : {}
      )
      GROUP_SPLITS = REGISTRY.counter(
        :jwallet_group_splits_total, labels: %i[name], docstring: "Groups the database refused whole, so tried in halves"
      )
      FEATURE_REQUESTS = REGISTRY.counter(
        :jwallet_feature_requests_total, labels: %i[feature outcome],
                                         docstring: "Requests that used a feature with a switch: ok or failed unexpectedly"
      )
      FEATURE_STOPS = REGISTRY.counter(
        :jwallet_feature_stops_total, labels: %i[feature scope],
                                      docstring: "Features that turned themselves off, for one shop or for everyone"
      )
      FEATURES_READ = REGISTRY.gauge(
        :jwallet_features_read_timestamp_seconds, docstring: "When this process last read the feature switches",
                                                  store_settings: SHARED ? { aggregation: :max } : {}
      )
      LOG_EVENTS = REGISTRY.counter(:jwallet_log_events_total, labels: %i[level], docstring: "Error and fatal log lines")

      PROCESS_START = REGISTRY.gauge(
        :jwallet_process_start_time_seconds, docstring: "When this process started; a change means it crashed or was restarted",
                                             store_settings: SHARED ? { aggregation: :max } : {}
      )
      PROCESS_START.set(Time.now.to_f)

      # A loss that never happened yet must still be visible as zero, so that
      # increase() sees the very first one.
      %i[look checkout act].each { |kind| TURNED_AWAY.increment(by: 0, labels: { kind: }) }
      [DB_RETRIES, DB_EXHAUSTED, DB_LOGIN_FAILURES, RISK_UNSAVED, LEDGER_LOG_SEALED,
       REPORTS_FEED_DIFFERENCES].each do |counter|
        counter.increment(by: 0)
      end
      %w[payments orders].each { |name| GROUP_SPLITS.increment(by: 0, labels: { name: }) }
      %w[error fatal].each { |level| LOG_EVENTS.increment(by: 0, labels: { level: }) }

      @collectors = []

      class << self
        # Registers a block that refreshes gauges just before each scrape.
        def on_scrape(&block) = @collectors << block

        def render
          @collectors.each do |collector|
            collector.call
          rescue StandardError => e
            Telemetry.logger.warn(event: "metrics.collector_failed", error: e.class.name)
          end
          Prometheus::Client::Formats::Text.marshal(REGISTRY)
        end

        def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)

        # Records that a background loop finished a pass. Health.loop_alive
        # and the LoopStalled alert read it.
        def beat(name)
          LOOP_LAST_SUCCESS.set(Time.now.to_i, labels: { loop: name })
          Health.beat(name)
        end
      end
    end
  end
end
