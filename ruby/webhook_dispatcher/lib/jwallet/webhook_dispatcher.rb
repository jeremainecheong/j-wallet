# frozen_string_literal: true

require "jwallet/shared"
require "jwallet/telemetry"

require_relative "webhook_dispatcher/config"
require_relative "webhook_dispatcher/tables"
require_relative "webhook_dispatcher/signature"
require_relative "webhook_dispatcher/retry_policy"
require_relative "webhook_dispatcher/url_guard"
require_relative "webhook_dispatcher/event"
require_relative "webhook_dispatcher/endpoints"
require_relative "webhook_dispatcher/fanout"
require_relative "webhook_dispatcher/http_sender"
require_relative "webhook_dispatcher/delivery_pool"
require_relative "webhook_dispatcher/starting_point"
require_relative "webhook_dispatcher/delivery_worker"
require_relative "webhook_dispatcher/resend"
require_relative "webhook_dispatcher/test_event"
require_relative "webhook_dispatcher/stats"

module Jwallet
  # Delivers outbox events to merchants as signed webhooks.
  #
  # Two processes share these classes:
  # - the Karafka consumer (karafka.rb) reads outbox topics and records one
  #   delivery per (event, endpoint) with Fanout, then commits its offset;
  # - bin/deliver runs DeliveryWorker, which claims due deliveries, POSTs
  #   them, records each attempt and schedules retries.
  #
  # Kafka and HTTP are both at least once, so merchants must deduplicate on
  # the event id (sent in the body and the JWallet-Event-Id header).
  module WebhookDispatcher
    class << self
      def db
        @db ||= prepare(Jwallet::Shared::Db.connect)
      end

      # Loads the Sequel extension for STRING[] columns. Call it on any
      # database handle passed to this module's classes.
      def prepare(db)
        db.extension(:pg_array)
        db
      end

      attr_writer :db, :config, :logger, :secrets

      # Encrypts signing secrets in the database. Its keys are its own, so the
      # delivery process, which talks to the internet, holds no other key.
      def secrets
        @secrets ||= Jwallet::Shared::FieldCipher.from_env("WEBHOOK_SECRET_KEYS")
      end

      def config
        @config ||= Config.from_env
      end

      def logger
        @logger ||= Jwallet::Telemetry.logger
      end
    end
  end
end
