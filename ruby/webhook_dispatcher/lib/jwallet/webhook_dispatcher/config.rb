# frozen_string_literal: true

require "logger"

module Jwallet
  module WebhookDispatcher
    # Settings, read once from the environment.
    Config = Data.define(
      :topics,              # outbox topics to consume
      :allow_private_hosts, # allow loopback and private addresses (local development only)
      :allow_http,          # allow plain http:// endpoint URLs (local development only)
      :retry_policy,
      :lease_seconds,       # how long a claimed delivery is hidden from other workers
      :batch_size,          # most deliveries claimed in one statement
      :concurrency,         # requests in flight at once in bin/deliver
      :poll_interval        # seconds to sleep when nothing is due
    ) do
      def self.from_env(env = ENV)
        new(
          topics: env.fetch("WEBHOOK_TOPICS", "jwallet.payments.v1").split(",").map(&:strip).reject(&:empty?),
          allow_private_hosts: env["WEBHOOK_ALLOW_PRIVATE_HOSTS"] == "1",
          allow_http: env["WEBHOOK_ALLOW_HTTP"] == "1",
          retry_policy: RetryPolicy.new(
            max_attempts: Integer(env.fetch("WEBHOOK_MAX_ATTEMPTS", "20")),
            base_delay: Float(env.fetch("WEBHOOK_RETRY_BASE_SECONDS", "60")),
            max_delay: Float(env.fetch("WEBHOOK_RETRY_MAX_SECONDS", "21600"))
          ),
          lease_seconds: Integer(env.fetch("WEBHOOK_LEASE_SECONDS", "60")),
          batch_size: Integer(env.fetch("WEBHOOK_BATCH_SIZE", "8")),
          concurrency: Integer(env.fetch("WEBHOOK_CONCURRENCY", "32")),
          poll_interval: Float(env.fetch("WEBHOOK_POLL_SECONDS", "0.1"))
        )
      end
    end
  end
end
