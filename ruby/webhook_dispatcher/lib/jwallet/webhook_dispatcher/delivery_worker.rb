# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Sends due deliveries. Several workers (processes) can run at once: each
    # claims a batch with FOR UPDATE SKIP LOCKED, bumps the attempt number and
    # pushes next_attempt_at forward by a lease, all in one statement, so no
    # transaction stays open across the network.
    #
    # If a worker dies mid-request, the lease runs out and another worker sends
    # the delivery again: merchants can get the same event twice, which is why
    # they deduplicate on the event id. The attempt number claimed is a fencing
    # token: a worker that outlived its lease cannot overwrite the outcome of a
    # newer attempt.
    class DeliveryWorker
      Claim = Data.define(:event_id, :endpoint_id, :attempt, :trigger, :body, :event_type, :traceparent, :test)

      def initialize(db: WebhookDispatcher.db, config: WebhookDispatcher.config, sender: nil,
                     logger: WebhookDispatcher.logger, clock: -> { Time.now })
        @db = db
        @config = config
        @policy = config.retry_policy
        @sender = sender || HttpSender.new(allow_private_hosts: config.allow_private_hosts, allow_http: config.allow_http)
        @logger = logger
        @clock = clock
        @start = StartingPoint.new
        @more_due = false
        @stopping = false
      end

      # Claims deliveries for a pool of config.concurrency threads until #stop
      # is called, then waits for the requests in flight. A failed claim
      # (CockroachDB restarting, a dropped connection) is logged and retried
      # after a pause that grows to MAX_ERROR_PAUSE: an error must not end the
      # loop, or deliveries silently stop until someone restarts the process.
      def run
        pool = DeliveryPool.new(size: @config.concurrency) { |claim| deliver_or_log(claim) }
        loop_until_stopped(pool)
      ensure
        pool&.shutdown
      end

      MAX_ERROR_PAUSE = 30

      def loop_until_stopped(pool)
        errors = 0
        until @stopping
          begin
            claimed = feed(pool)
            errors = 0
            Jwallet::Telemetry::Metrics.beat("webhook-delivery")
          rescue StandardError => e
            errors += 1
            pause = [@config.poll_interval * (2**errors), MAX_ERROR_PAUSE].min
            @logger.error(event: "delivery.batch_failed", error: e.class.name, message: e.message, retry_in_s: pause.round(1))
            sleep(pause) unless @stopping
            next
          end
          sleep(@config.poll_interval) if claimed.zero? && !@stopping
        end
      end

      def stop
        @stopping = true
      end

      # Claims no more than the pool can start at once, so a claimed delivery
      # never waits behind a slow one while its lease runs out. Endpoints that
      # already hold half of the pool are passed over: one merchant's hanging
      # server must not delay everyone else's webhooks. Returns how many were
      # claimed.
      #
      # While more are due than there are threads, it waits until a full batch
      # can start (or poll_interval passed). Asking the database each time one
      # thread is free cost as much as the deliveries themselves.
      def feed(pool)
        idle = pool.wait_until_idle(@config.poll_interval, at_least: @more_due ? @config.batch_size : 1)
        return 0 if idle.zero?

        limit = [idle, @config.batch_size].min
        claims = claim(limit, except: pool.busy_endpoints)
        @more_due = claims.size == limit
        claims.each { |c| pool.push(c) }
        claims.size
      end

      # Claims and sends one batch, one at a time. Returns how many were attempted.
      def work_once
        claims = claim(@config.batch_size)
        claims.each { |c| deliver(c) }
        claims.size
      end

      CLAIMED = %i[event_id endpoint_id attempts pending_trigger body event_type traceparent test].freeze

      # Takes up to limit due deliveries, oldest first, skipping endpoints in
      # except and rows other workers are claiming.
      def claim(limit, except: [])
        rows = Jwallet::Shared::Db.retrying(@db) do
          @db[Tables::DELIVERIES].from(Sequel.as(Tables::DELIVERIES, :d), due(limit, except).as(:due))
                                 .where(Sequel[:d][:event_id] => Sequel[:due][:event_id],
                                        Sequel[:d][:endpoint_id] => Sequel[:due][:endpoint_id])
                                 .returning(*CLAIMED.map { Sequel[:d][it] }, Sequel[:due][:next_attempt_at].as(:due_at))
                                 .update(attempts: Sequel[:d][:attempts] + 1,
                                         next_attempt_at: in_seconds(@config.lease_seconds))
        end
        @start.found(except, rows.map { it[:due_at] })
        rows.map { |row| to_claim(row) }
      end

      def to_claim(row)
        Claim.new(event_id: row[:event_id], endpoint_id: row[:endpoint_id], attempt: row[:attempts],
                  trigger: row[:pending_trigger], body: row[:body], event_type: row[:event_type],
                  traceparent: row[:traceparent], test: row[:test])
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
        result = @sender.post(endpoint[:url], claim.body, headers(claim, Endpoints.reveal(endpoint[:id], endpoint[:secret])))
        record(claim, result, started_at)
        log(claim, result)
        result
      end

      # Failing to record an outcome is not fatal: the lease runs out and the
      # delivery is sent again.
      def deliver_or_log(claim)
        deliver(claim)
      rescue StandardError => e
        # It is sent again when its lease ends.
        @logger.error(event: "delivery.not_recorded", event_id: claim.event_id, endpoint_id: claim.endpoint_id,
                      attempt: claim.attempt, error: e.class.name, message: e.message)
      end

      def due(limit, except)
        due = @db[Tables::DELIVERIES].where(status: "PENDING").where(Sequel.lit("next_attempt_at <= now()"))
        due = due.exclude(endpoint_id: except) if except.any?
        from = @start.for(except)
        due = due.where { next_attempt_at >= from } if from
        due.select(:event_id, :endpoint_id, :next_attempt_at).order(:next_attempt_at).limit(limit).for_update.skip_locked
      end

      def headers(claim, secret)
        {
          Signature::HEADER => Signature.header(claim.body, secret, timestamp: @clock.call.to_i),
          "JWallet-Event-Id" => claim.event_id,
          "JWallet-Event-Type" => claim.event_type,
          "JWallet-Delivery-Attempt" => claim.attempt.to_s
        }
      end

      # The attempt row and the delivery's new state, in one statement. The
      # attempt is kept even when a newer one owns the delivery by now.
      def record(claim, result, started_at)
        attempt = @db[Tables::ATTEMPTS].returning(:attempt).with_sql(
          :insert_sql,
          event_id: claim.event_id, endpoint_id: claim.endpoint_id, attempt: claim.attempt, trigger: claim.trigger,
          outcome: result.success? ? "SUCCEEDED" : "FAILED", response_status: result.status,
          response_body: result.body, error: result.error, started_at:, duration_ms: result.duration_ms
        )
        Jwallet::Shared::Db.retrying(@db) { fenced(claim).with(:attempt, attempt).update(outcome_columns(claim, result)) }
      end

      def outcome_columns(claim, result)
        common = {
          last_attempt_at: Sequel::CURRENT_TIMESTAMP, last_response_status: result.status,
          last_error: result.error || (result.success? ? nil : "HTTP #{result.status}"), pending_trigger: "AUTOMATIC"
        }
        if result.success?
          common.merge(status: "SUCCEEDED", delivered_at: Sequel::CURRENT_TIMESTAMP)
        elsif claim.test || @policy.exhausted?(claim.attempt)
          common.merge(status: "FAILED")
        else
          common.merge(next_attempt_at: in_seconds(@policy.delay_after(claim.attempt)))
        end
      end

      def cancel(claim, reason)
        Jwallet::Shared::Db.retrying(@db) { fenced(claim).update(status: "CANCELLED", last_error: reason) }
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
