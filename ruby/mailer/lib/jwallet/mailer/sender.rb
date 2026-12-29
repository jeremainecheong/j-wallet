# frozen_string_literal: true

require "jwallet/telemetry"
require_relative "providers"
require_relative "rate_limiter"

module Jwallet
  module Mailer
    # Delivers queued emails. Senders (threads or processes) claim a batch
    # with FOR UPDATE SKIP LOCKED, take a lease and commit before talking to
    # the provider, so no transaction waits on the network.
    #
    # At most one copy goes out: claiming marks the email in doubt, and only
    # a definite answer clears that. An email left in doubt (a timeout, a
    # sender that died) is sent again under the same idempotency key, and
    # only while the provider still remembers the key; after that it is
    # FAILED rather than risked twice. The attempt number is a fencing token,
    # so a sender that outlived its lease cannot overwrite a newer outcome.
    class Sender
      Claim = Data.define(:id, :attempt, :template, :recipient, :dedupe_key, :data, :secrets, :in_doubt_since)

      BASE_DELAY = 2.0
      MAX_DELAY = 30 * 60
      GIVE_UP_AFTER = 3 * 24 * 60 * 60
      MAX_ERROR_PAUSE = 30

      attr_reader :provider

      def initialize(db: Mailer.db, config: Mailer.config, provider: nil, logger: Mailer.logger)
        @db = db
        @config = config
        @provider = provider || Providers.build(config)
        @limiter = RateLimiter.new(config.max_per_second)
        @logger = logger
        @stopping = false
      end

      def run
        Array.new(@config.concurrency) { Thread.new { loop_until_stopped } }.each(&:join)
      end

      def stop = @stopping = true

      # Sends one batch. Returns how many emails were claimed.
      def work_once
        expire
        claims = claim
        claims.each { |c| handle(c) }
        claims.size
      end

      def claim
        Jwallet::Shared::Db.transaction(@db) do
          rows = due.order(:priority, :next_attempt_at).limit(@config.batch_size).for_update.skip_locked.all
          rows.map do |row|
            attempt = row[:attempts] + 1
            @db[Queue::TABLE].where(id: row[:id]).update(
              attempts: attempt, next_attempt_at: from_now(@config.lease_seconds),
              in_doubt_since: Sequel.function(:coalesce, :in_doubt_since, Sequel::CURRENT_TIMESTAMP)
            )
            Claim.new(attempt:, **row.slice(:id, :template, :recipient, :dedupe_key, :data, :secrets, :in_doubt_since))
          end
        end
      end

      def handle(claim)
        return settle(claim, "FAILED", last_error: "unknown outcome; not sent again") if too_late_to_ask_again?(claim)
        unless !@provider.external? || @config.allowed?(claim.recipient)
          return settle(claim, "FAILED", last_error: "recipient not in MAIL_ALLOWED_RECIPIENTS")
        end

        @limiter.wait
        message_id = @provider.deliver(render(claim))
        settle(claim, "SENT", provider: @provider.name, provider_message_id: message_id, last_error: nil,
                              sent_at: Sequel::CURRENT_TIMESTAMP)
      rescue Providers::Rejected, Templates::Unknown, KeyError, OpenSSL::Cipher::CipherError => e
        settle(claim, "FAILED", last_error: describe(e))
      rescue Providers::Deferred => e
        # Certainly not sent, so back to the doubt it had before this attempt.
        postpone(claim, e, e.retry_in, in_doubt_since: claim.in_doubt_since)
      rescue Sequel::Error
        raise
      rescue StandardError => e
        postpone(claim, e, nil)
      end

      private

      def loop_until_stopped
        errors = 0
        until @stopping
          begin
            sent = work_once
            errors = 0
            Jwallet::Telemetry::Metrics.beat("mail-sender")
          rescue StandardError => e
            errors += 1
            pause = [@config.poll_interval * (2**errors), MAX_ERROR_PAUSE].min
            @logger.error("batch failed (#{e.class}: #{e.message}); retrying in #{pause.round(1)}s")
            sleep(pause) unless @stopping
            next
          end
          sleep(@config.poll_interval) if sent.zero? && !@stopping
        end
      end

      def due
        @db[Queue::TABLE].where(status: "PENDING").where(Sequel.lit("next_attempt_at <= now()"))
      end

      # Codes that stopped working, and emails refused for GIVE_UP_AFTER.
      def expire
        due.where(Sequel.lit("expires_at <= now()")).update(status: "EXPIRED", secrets: nil)
        due.where(Sequel.lit("created_at <= now() - ?::INTERVAL", "#{GIVE_UP_AFTER} seconds")).update(status: "FAILED",
                                                                                                      secrets: nil)
      end

      def too_late_to_ask_again?(claim)
        claim.in_doubt_since && Time.now - claim.in_doubt_since > @provider.idempotency_window
      end

      def render(claim)
        data = claim.data.is_a?(String) ? JSON.parse(claim.data) : claim.data.to_h
        data = data.merge(Vault.open(claim.secrets.to_s, context: claim.dedupe_key)) if claim.secrets
        Mailer.render(claim.template, data, id: claim.id, to: claim.recipient, config: @config)
      end

      def settle(claim, status, **columns)
        fenced(claim).update(status:, secrets: nil, **columns)
        @logger.public_send(status == "SENT" ? :info : :error,
                            "email=#{claim.id} template=#{claim.template} attempt=#{claim.attempt} #{status.downcase}" \
                            "#{" (#{columns[:last_error]})" if columns[:last_error]}")
      end

      def postpone(claim, error, retry_in, **columns)
        wait = retry_in || backoff(claim.attempt)
        fenced(claim).update(next_attempt_at: from_now(wait), last_error: describe(error), **columns)
        @logger.warn("email=#{claim.id} attempt=#{claim.attempt} retrying in #{wait.round(1)}s (#{describe(error)})")
      end

      def fenced(claim) = @db[Queue::TABLE].where(id: claim.id, attempts: claim.attempt, status: "PENDING")

      def backoff(attempt) = [BASE_DELAY * (2**(attempt - 1)), MAX_DELAY].min * rand(0.5..1.0)

      def describe(error) = "#{error.class.name.split('::').last}: #{error.message}"[0, 500]

      def from_now(seconds) = Sequel.lit("now() + ?::INTERVAL", "#{seconds.round(3)} seconds")
    end
  end
end
