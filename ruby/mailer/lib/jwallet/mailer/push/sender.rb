# frozen_string_literal: true

require "jwallet/telemetry"
require "net/http"
require "web-push"
require_relative "../push"

module Jwallet
  module Mailer
    module Push
      # Hands queued notifications to the browsers' push services. Claimed like
      # emails (SKIP LOCKED, a lease, the attempt number as fence), but unlike
      # an email one may go out twice after a crash: it carries a tag, so the
      # second takes the first one's place on the screen.
      class Sender
        Claim = Data.define(:id, :subscription_id, :attempt, :content, :expires_at, :device)

        # A batch must be done, slow push service or not, before its lease runs out.
        BATCH = 5
        THREADS = 3
        LEASE_SECONDS = 120
        BASE_DELAY = 5.0
        MAX_DELAY = 15 * 60
        TIMEOUT = 10
        # The app is closed; money coming in is worth waking the phone for.
        URGENCY = "high"
        VAPID_SECONDS = 12 * 60 * 60
        GONE = [404, 410].freeze

        class Deferred < StandardError
        end

        class Refused < StandardError
        end

        def initialize(db: Mailer.db, config: Mailer.config, logger: Mailer.logger)
          @db = db
          @config = config
          @logger = logger
          @stopping = false
        end

        def run = Array.new(THREADS) { Thread.new { loop_until_stopped } }.each(&:join)

        def stop = @stopping = true

        # Sends one batch. Returns how many were claimed.
        def work_once
          due.where(Sequel.lit("expires_at <= now()")).update(status: "EXPIRED")
          claim.each { handle(it) }.size
        end

        private

        def loop_until_stopped
          errors = 0
          until @stopping
            begin
              pause = work_once.zero? ? @config.poll_interval : 0
              errors = 0
              Jwallet::Telemetry::Metrics.beat("push-sender")
            rescue StandardError => e
              errors += 1
              pause = [@config.poll_interval * (2**errors), 30].min
              @logger.error("push batch failed (#{e.class}: #{e.message}); retrying in #{pause.round(1)}s")
            end
            sleep(pause) unless @stopping || pause.zero?
          end
        end

        def due = @db[Queue::TABLE].where(status: "PENDING").where(Sequel.lit("next_attempt_at <= now()"))

        def claim
          Jwallet::Shared::Db.transaction(@db) do
            rows = due.order(:next_attempt_at).limit(BATCH).for_update.skip_locked.all
            devices = @db[Devices::TABLE].where(id: rows.map { it[:subscription_id] }).as_hash(:id)
            rows.map do |row|
              attempt = row[:attempts] + 1
              @db[Queue::TABLE].where(id: row[:id]).update(attempts: attempt, next_attempt_at: from_now(LEASE_SECONDS))
              Claim.new(attempt:, device: devices[row[:subscription_id]],
                        **row.slice(:id, :subscription_id, :content, :expires_at))
            end
          end
        end

        def handle(claim)
          return if claim.device.nil? # Signed out in between; the message went with it.

          post(claim)
          settle(claim, "SENT", last_error: nil, sent_at: Sequel::CURRENT_TIMESTAMP)
        rescue Refused, OpenSSL::OpenSSLError, ArgumentError, KeyError => e
          settle(claim, "FAILED", last_error: describe(e))
        rescue Sequel::Error
          raise
        rescue StandardError => e
          postpone(claim, e)
        end

        def post(claim)
          device = Devices.open(claim.device)
          endpoint = device.fetch("endpoint")
          raise Refused, "not a push service we know" unless Devices.service?(endpoint)

          sealed = WebPush::Encryption.encrypt(JSON.generate(message(claim)), device.fetch("p256dh"), device.fetch("auth"))
          code = request(URI.parse(endpoint), claim, sealed).code.to_i
          return if code.between?(200, 299)
          return forget(claim, code) if GONE.include?(code)

          raise (code == 429 || code >= 500 ? Deferred : Refused), "the push service answered #{code}"
        end

        def request(uri, claim, body)
          http = Net::HTTP.new(uri.host, uri.port)
          http.use_ssl = true
          http.open_timeout = http.read_timeout = http.write_timeout = TIMEOUT
          http.request(Net::HTTP::Post.new(uri.request_uri, headers(uri, claim)).tap { it.body = body })
        end

        def headers(uri, claim)
          { "Content-Type" => "application/octet-stream", "Content-Encoding" => "aes128gcm", "Urgency" => URGENCY,
            "TTL" => [(claim.expires_at - Time.now).to_i, 0].max.to_s,
            # A phone that was off gets the newest per tag, not every one.
            "Topic" => Digest::SHA256.hexdigest(content(claim).fetch("tag"))[0, 32],
            "Authorization" => "vapid t=#{token(uri)}, k=#{Key.public_key}" }
        end

        def token(uri)
          JWT.encode({ aud: "https://#{uri.host}", exp: Time.now.to_i + VAPID_SECONDS, sub: @config.web_base_url },
                     Key.pair, "ES256", { typ: "JWT" })
        end

        # The declarative form Safari shows by itself; public/sw.js reads the same words elsewhere.
        def message(claim)
          content = content(claim)
          { web_push: 8030,
            notification: { title: content["title"], body: content["body"], tag: content["tag"], lang: "en",
                            navigate: "#{@config.web_base_url}#{content['path'] || home(claim)}" } }
        end

        def home(claim) = claim.device[:audience] == "buyer" ? "/wallet" : "/dashboard"

        def content(claim) = claim.content.is_a?(String) ? JSON.parse(claim.content) : claim.content.to_h

        # Notifications were turned off on the device, or the app was deleted. Its queue goes with it.
        def forget(claim, code)
          @db[Devices::TABLE].where(id: claim.subscription_id).delete
          @logger.info("push device=#{claim.subscription_id} is gone (#{code})")
        end

        def settle(claim, status, **columns)
          fenced(claim).update(status:, **columns)
          @logger.public_send(status == "SENT" ? :info : :error,
                              "push=#{claim.id} attempt=#{claim.attempt} #{status.downcase}" \
                              "#{" (#{columns[:last_error]})" if columns[:last_error]}")
        end

        def postpone(claim, error)
          wait = [BASE_DELAY * (2**(claim.attempt - 1)), MAX_DELAY].min * rand(0.5..1.0)
          fenced(claim).update(next_attempt_at: from_now(wait), last_error: describe(error))
          @logger.warn("push=#{claim.id} attempt=#{claim.attempt} retrying in #{wait.round(1)}s (#{describe(error)})")
        end

        def fenced(claim) = @db[Queue::TABLE].where(id: claim.id, attempts: claim.attempt, status: "PENDING")

        def describe(error) = "#{error.class.name.split('::').last}: #{error.message}"[0, 500]

        def from_now(seconds) = Sequel.lit("now() + ?::INTERVAL", "#{seconds.round(3)} seconds")
      end
    end
  end
end
