# frozen_string_literal: true

module Jwallet
  module Mailer
    # Settings, read once from the environment.
    Config = Data.define(
      :provider,       # inbox, smtp or resend (Providers)
      :from,
      :reply_to,
      :web_base_url,   # where links and images in emails point
      :allowed,        # recipients a real provider may mail: ["*"], or addresses and "@domain" entries
      :batch_size,
      :concurrency,    # sending threads in bin/sender
      :max_per_second, # across those threads; Resend allows 10 requests a second per team
      :poll_interval,
      :lease_seconds   # how long a claimed email is hidden from other senders
    ) do
      def self.from_env(env = ENV)
        new(
          provider: env.fetch("MAIL_PROVIDER", "inbox"),
          from: env.fetch("MAIL_FROM", "jwallet <hello@jwallet.example>"),
          reply_to: env["MAIL_REPLY_TO"].to_s.empty? ? nil : env["MAIL_REPLY_TO"],
          web_base_url: env.fetch("WEB_BASE_URL", "http://localhost:3000").chomp("/"),
          allowed: env.fetch("MAIL_ALLOWED_RECIPIENTS", "").downcase.split(",").map(&:strip).reject(&:empty?),
          batch_size: Integer(env.fetch("MAIL_BATCH_SIZE", "10")),
          concurrency: Integer(env.fetch("MAIL_CONCURRENCY", "4")),
          max_per_second: Float(env.fetch("MAIL_MAX_PER_SECOND", "8")),
          poll_interval: Float(env.fetch("MAIL_POLL_SECONDS", "0.5")),
          lease_seconds: Integer(env.fetch("MAIL_LEASE_SECONDS", "60"))
        )
      end

      def allowed?(address)
        address = address.downcase
        allowed.any? { |entry| entry == "*" || entry == address || (entry.start_with?("@") && address.end_with?(entry)) }
      end
    end
  end
end
