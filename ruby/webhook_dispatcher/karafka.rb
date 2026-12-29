# frozen_string_literal: true

# Karafka boot file: bundle exec karafka server
$LOAD_PATH.unshift(File.expand_path("lib", __dir__))
require "jwallet/webhook_dispatcher"
require "jwallet/webhook_dispatcher/outbox_consumer"

class KarafkaApp < Karafka::App
  setup do |config|
    config.kafka = { "bootstrap.servers": ENV.fetch("KAFKA_BROKERS", "localhost:9092") }
    config.client_id = "jwallet-webhook-dispatcher"
    config.group_id = ENV.fetch("WEBHOOK_CONSUMER_GROUP", "webhook-dispatcher")
    # How long a poll waits to fill a batch: the most this adds to a webhook.
    config.max_wait_time = 50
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
