# frozen_string_literal: true

# Karafka boot file: bundle exec karafka server
$LOAD_PATH.unshift(File.expand_path("lib", __dir__))
require "jwallet/telemetry/database"
require "jwallet/telemetry/kafka"
require "jwallet/mailer"
require "jwallet/mailer/outbox_consumer"

Jwallet::Telemetry.setup("mail-consumer")
Jwallet::Telemetry::Database.install!
Jwallet::Telemetry::Database.watch(Jwallet::Mailer.db)
Jwallet::Mailer.logger = Jwallet::Telemetry.logger

class KarafkaApp < Karafka::App
  setup do |config|
    config.kafka = { "bootstrap.servers": ENV.fetch("KAFKA_BROKERS", "localhost:9092"),
                     "statistics.interval.ms": Jwallet::Telemetry::Kafka::STATISTICS_EVERY_MS }
    config.client_id = "jwallet-mailer"
    config.group_id = ENV.fetch("MAIL_CONSUMER_GROUP", "mailer")
    config.logger = Jwallet::Mailer.logger
  end

  routes.draw do
    # Orders and payouts are on the first topic, wallet money and money requests on the second.
    ENV.fetch("MAIL_TOPICS", "jwallet.payments.v1,jwallet.ledger.v1").split(",").each do |name|
      topic name do
        consumer Jwallet::Mailer::OutboxConsumer
        # Old events are skipped by age (Notifications::MAX_AGE), so a new
        # consumer group does not mail receipts for past orders.
        initial_offset "earliest"
      end
    end
  end
end

Jwallet::Telemetry::Kafka.watch(KarafkaApp)
