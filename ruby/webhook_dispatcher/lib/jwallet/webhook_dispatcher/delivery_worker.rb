# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Sends due deliveries. Several workers (threads or processes) can run at
    # once: each claims a batch with FOR UPDATE SKIP LOCKED, bumps the attempt
    # number and pushes next_attempt_at forward by a lease, then commits before
    # any HTTP request, so no transaction stays open across the network.
    #
    # If a worker dies mid-request, the lease runs out and another worker sends
    # the delivery again: merchants can get the same event twice, which is why
    # they deduplicate on the event id. The attempt number claimed is a fencing
    # token: a worker that outlived its lease cannot overwrite the outcome of a
    # newer attempt.
    class DeliveryWorker
      Claim = Data.define(:event_id, :endpoint_id, :attempt, :trigger, :body, :event_type, :traceparent)

      def initialize(db: WebhookDispatcher.db, config: WebhookDispatcher.config, sender: nil,
                     logger: WebhookDispatcher.logger, clock: -> { Time.now })
        @db = db
        @config = config
        @policy = config.retry_policy
        @sender = sender || HttpSender.new(allow_private_hosts: config.allow_private_hosts, allow_http: config.allow_http)
        @logger = logger
        @clock = clock
        @stopping = false
      end

      # Runs config.concurrency threads until #stop is called. A failed batch
      # (CockroachDB restarting, a dropped connection) is logged and retried
      # after a pause that grows to MAX_ERROR_PAUSE: an error must not end the
      # thread, or deliveries silently stop until someone restarts the process.
      def run
        threads = Array.new(@config.concurrency) { Thread.new { loop_until_stopped } }
        threads.each(&:join)
      end

      MAX_ERROR_PAUSE = 30

      def loop_until_stopped
        errors = 0
        until @stopping
          begin
            sent = work_once
            errors = 0
            Jwallet::Telemetry::Metrics.beat("webhook-delivery")
          rescue StandardError => e
            errors += 1
            pause = [@config.poll_interval * (2**errors), MAX_ERROR_PAUSE].min
            @logger.error(event: "delivery.batch_failed", error: e.class.name, message: e.message, retry_in_s: pause.round(1))
            sleep(pause) unless @stopping
            next
          end
          sleep(@config.poll_interval) if sent.zero? && !@stopping
        end
      end

      def stop
        @stopping = true
      end

      # Claims and sends one batch. Returns how many were attempted.
      def work_once
        claims = claim(@config.batch_size)
        claims.each { |c| deliver(c) }
        claims.size
      end

      def claim(limit)
        Jwallet::Shared::Db.transaction(@db) do
          rows = @db[Tables::DELIVERIES]
                 .where(status: "PENDING")
                 .where(Sequel.lit("next_attempt_at <= now()"))
                 .order(:next_attempt_at).limit(limit)
                 .for_update.skip_locked
                 .select(:event_id, :endpoint_id, :attempts, :pending_trigger, :body, :event_type, :traceparent)
                 .all
          rows.map do |row|
            attempt = row[:attempts] + 1
            @db[Tables::DELIVERIES].where(event_id: row[:event_id], endpoint_id: row[:endpoint_id])
                                   .update(attempts: attempt, next_attempt_at: in_seconds(@config.lease_seconds))
            Claim.new(event_id: row[:event_id], endpoint_id: row[:endpoint_id], attempt:,
                      trigger: row[:pending_trigger], body: row[:body], event_type: row[:event_type],
                      traceparent: row[:traceparent])
          end
        end
      end

      # Each attempt continues the trace of the payment the event is about. The
      # merchant's server is not told: our trace ids are not its business.
      def deliver(claim)
        parent = Jwallet::Telemetry::Tracing.parent_from("traceparent" => claim.traceparent)
        Jwallet::Telemetry::Tracing.in_span("deliver #{claim.event_type}", kind: :client, parent:) do |span|
          result = send_to_endpoint(claim)
          span.add_attributes({ "jwallet.event_id" => claim.event_id, "jwallet.delivery_attempt" => claim.attempt,
                                "http.response.status_code" => result&.status }.compact)
          span.status = OpenTelemetry::Trace::Status.error("not delivered") if result && !result.success?
          result
        end
      end

      private

      def send_to_endpoint(claim)
        endpoint = @db[Tables::ENDPOINTS].where(id: claim.endpoint_id).first
        return cancel(claim, "endpoint disabled") unless endpoint && endpoint[:status] == "ENABLED"

        started_at = @clock.call
        result = @sender.post(endpoint[:url], claim.body, headers(claim, endpoint[:secret]))
        record(claim, result, started_at)
        log(claim, result)
        result
      end

      def headers(claim, secret)
        {
          Signature::HEADER => Signature.header(claim.body, secret, timestamp: @clock.call.to_i),
          "JWallet-Event-Id" => claim.event_id,
          "JWallet-Event-Type" => claim.event_type,
          "JWallet-Delivery-Attempt" => claim.attempt.to_s
        }
      end

      def record(claim, result, started_at)
        Jwallet::Shared::Db.transaction(@db) do
          @db[Tables::ATTEMPTS].insert(
            event_id: claim.event_id, endpoint_id: claim.endpoint_id, attempt: claim.attempt, trigger: claim.trigger,
            outcome: result.success? ? "SUCCEEDED" : "FAILED", response_status: result.status,
            response_body: result.body, error: result.error, started_at:, duration_ms: result.duration_ms
          )
          fenced(claim).update(outcome_columns(claim, result))
        end
      end

      def outcome_columns(claim, result)
        common = {
          last_attempt_at: Sequel::CURRENT_TIMESTAMP, last_response_status: result.status,
          last_error: result.error || (result.success? ? nil : "HTTP #{result.status}"), pending_trigger: "AUTOMATIC"
        }
        if result.success?
          common.merge(status: "SUCCEEDED", delivered_at: Sequel::CURRENT_TIMESTAMP)
        elsif @policy.exhausted?(claim.attempt)
          common.merge(status: "FAILED")
        else
          common.merge(next_attempt_at: in_seconds(@policy.delay_after(claim.attempt)))
        end
      end

      def cancel(claim, reason)
        Jwallet::Shared::Db.transaction(@db) { fenced(claim).update(status: "CANCELLED", last_error: reason) }
        nil
      end

      # The delivery row, only while this worker's claimed attempt is current.
      def fenced(claim)
        @db[Tables::DELIVERIES].where(event_id: claim.event_id, endpoint_id: claim.endpoint_id,
                                      attempts: claim.attempt, status: "PENDING")
      end

      def in_seconds(seconds) = Sequel.lit("now() + ?::INTERVAL", "#{seconds.round(3)} seconds")

      def log(claim, result)
        outcome = result.success? ? "delivered" : "failed"
        Jwallet::Telemetry::Metrics::WEBHOOK_ATTEMPTS.observe(result.duration_ms / 1000.0, labels: { outcome: })
        @logger.info({ event: "webhook.#{outcome}", event_id: claim.event_id, event_type: claim.event_type,
                       endpoint_id: claim.endpoint_id, attempt: claim.attempt, status: result.status, error: result.error,
                       duration_ms: result.duration_ms }.compact)
      end
    end
  end
end
