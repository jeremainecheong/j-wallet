# frozen_string_literal: true

# Karafka boot file: bundle exec karafka server
$LOAD_PATH.unshift(File.expand_path("lib", __dir__))
require "jwallet/telemetry/database"
require "jwallet/webhook_dispatcher"
require "jwallet/webhook_dispatcher/outbox_consumer"

Jwallet::Telemetry.setup("webhook-dispatcher")
Jwallet::Telemetry::Database.install!
Jwallet::Telemetry::Database.watch(Jwallet::WebhookDispatcher.db)

class KarafkaApp < Karafka::App
  setup do |config|
    config.kafka = { "bootstrap.servers": ENV.fetch("KAFKA_BROKERS", "localhost:9092"), "statistics.interval.ms": 5_000 }
    config.client_id = "jwallet-webhook-dispatcher"
    config.group_id = ENV.fetch("WEBHOOK_CONSUMER_GROUP", "webhook-dispatcher")
    config.logger = Jwallet::WebhookDispatcher.logger
  end

  routes.draw do
    Jwallet::WebhookDispatcher.config.topics.each do |name|
      topic name do
        consumer Jwallet::WebhookDispatcher::OutboxConsumer
        # The changefeed may publish before anyone has consumed the topic.
        initial_offset "earliest"
      end
    end
  end
end

# How far behind the consumer is, from librdkafka's own statistics.
KarafkaApp.monitor.subscribe("statistics.emitted") do |event|
  event[:statistics].fetch("topics", {}).each do |topic, data|
    data.fetch("partitions", {}).each do |partition, stats|
      lag = stats["consumer_lag_stored"] || stats["consumer_lag"]
      next if partition == "-1" || lag.nil? || lag.negative?

      Jwallet::Telemetry::Metrics::CONSUMER_LAG.set(lag, labels: { topic:, partition: })
    end
  end
end
