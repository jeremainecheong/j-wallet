# frozen_string_literal: true

require "json"
require "jwallet/telemetry"
require "rack"
require "stripe"
require "temporalio/client"

module Jwallet
  module StripeBridge
    # Receives Stripe webhooks. It verifies the signature, stores the event
    # once by Stripe's event id, and hands it to a workflow. It never applies a
    # business effect itself: answering 2xx quickly matters more than doing
    # work here, and Stripe may deliver an event twice or out of order.
    class WebhookApp
      # Stripe's events are a few kilobytes. Anyone can post here, and the body
      # has to be read before its signature can be checked.
      MAX_BODY = 1024 * 1024

      JSON_HEADERS = { "content-type" => "application/json" }.freeze

      def initialize(store:, dispatcher:, secret: ENV.fetch("STRIPE_WEBHOOK_SECRET"), logger: Jwallet::Telemetry.logger)
        @secret = secret
        @store = store
        @dispatcher = dispatcher
        @logger = logger
      end

      def call(env)
        req = Rack::Request.new(env)
        return [200, { "content-type" => "text/plain" }, ["ok"]] if req.get? && req.path_info == "/healthz"
        return [404, {}, []] unless req.post? && req.path_info == "/stripe/webhooks"

        payload = req.body.read(MAX_BODY + 1).to_s
        return [413, JSON_HEADERS, [JSON.generate(error: "too large")]] if payload.bytesize > MAX_BODY

        event = Stripe::Webhook.construct_event(payload, env["HTTP_STRIPE_SIGNATURE"].to_s, @secret)
        stored = StoredEvent.from_stripe(event)
        describe(env, stored)
        first_time = @store.record(stored, payload:)
        count(first_time ? "accepted" : "duplicate")
        dispatch(stored)
        [200, JSON_HEADERS, [JSON.generate(received: true, duplicate: !first_time)]]
      rescue Stripe::SignatureVerificationError, JSON::ParserError
        count("rejected")
        [400, JSON_HEADERS, [JSON.generate(error: "invalid signature or payload")]]
      end

      private

      # The event is stored, so a failed hand-off is not lost: the sweeper
      # dispatches it again. Stripe gets its 2xx either way, and a redelivery
      # dispatches again too (the workflow id makes that a no-op).
      def dispatch(stored)
        @dispatcher.dispatch(stored)
      rescue StandardError => e
        count("not_dispatched")
        @logger.warn(event: "stripe_event.not_dispatched", stripe_event_id: stored.stripe_event_id,
                     error: e.class.name, message: e.message)
      end

      def count(outcome) = Jwallet::Telemetry::Metrics::STRIPE_WEBHOOKS.increment(labels: { outcome: })

      # Stripe does not send our trace back, so a webhook starts a trace of its
      # own. These ids are how to find it from the payment's side.
      def describe(env, stored)
        metadata = stored.object["metadata"]
        env["jwallet.ids"] = {
          "stripe_event_id" => stored.stripe_event_id, "stripe_object_id" => stored.stripe_object_id,
          "attempt_id" => (metadata["jwallet_attempt_id"] if metadata.is_a?(Hash)),
          "order_id" => (metadata["jwallet_order_id"] if metadata.is_a?(Hash))
        }.compact
      end
    end

    # What a workflow needs to know about a stored Stripe event. (The member is
    # stripe_object_id because Data already defines #object_id.)
    StoredEvent = Data.define(:stripe_event_id, :type, :stripe_object_id, :account, :object) do
      def self.from_stripe(event)
        object = event.data.object
        new(stripe_event_id: event.id, type: event.type, stripe_object_id: object.id.to_s,
            account: event.respond_to?(:account) ? event.account : nil,
            object: JSON.parse(JSON.generate(object.to_hash)))
      end

      # A stored row: the stripe_event_id and type columns are authoritative
      # (NOT NULL), so a payload missing them, or not a JSON object at all,
      # still yields a dispatchable event instead of stopping the sweep.
      def self.from_row(row)
        event = parse(row[:payload])
        object = event.dig("data", "object")
        object = {} unless object.is_a?(Hash)
        new(stripe_event_id: row[:stripe_event_id], type: row[:type], stripe_object_id: object["id"].to_s,
            account: event["account"], object:)
      end

      def self.parse(payload)
        event = payload.is_a?(String) ? JSON.parse(payload) : JSON.parse(JSON.generate(payload.to_hash))
        event.is_a?(Hash) ? event : {}
      rescue JSON::ParserError, NoMethodError
        {}
      end

      # Workflow input, plain JSON.
      def to_input
        { "stripe_event_id" => stripe_event_id, "type" => type, "object_id" => stripe_object_id,
          "account" => account, "object" => object }
      end
    end

    # integration.stripe_events through Sequel.
    class EventStore
      def initialize(db) = @db = db

      # Inserts the event; returns false when Stripe's event id is already
      # stored. source is "webhook" (Stripe delivered it) or "backfill" (we
      # had to fetch it).
      def record(stored, payload:, source: "webhook")
        inserted = table.insert_conflict(target: :stripe_event_id).returning(:stripe_event_id).insert(
          stripe_event_id: stored.stripe_event_id, type: stored.type, object_id: stored.stripe_object_id,
          payload: Sequel.cast(payload, :jsonb), source:
        )
        !inserted.empty?
      end

      # Those of the given event ids that are stored.
      def known(event_ids) = table.where(stripe_event_id: event_ids).select_map(:stripe_event_id)

      # Events received more than `older_than` seconds ago that no workflow has
      # marked applied and whose next try is due. Least tried first, so events
      # that keep failing never hold up the others.
      def unapplied(older_than:, limit: 100)
        table.where(applied_at: nil).where { received_at < Sequel.lit("now() - ?::INTERVAL", "#{older_than} seconds") }
             .where { (next_dispatch_at =~ nil) | (next_dispatch_at <= Sequel.lit("now()")) }
             .order(:dispatch_attempts, :received_at).limit(limit).select(:stripe_event_id, :type, :payload)
             .map { |row| StoredEvent.from_row(row) }
      end

      # Counts a re-dispatch. The next waits twice as long: 1 minute, 2, 4 ...
      # up to 6 hours.
      def dispatched(stripe_event_id)
        table.where(stripe_event_id:).update(
          dispatch_attempts: Sequel[:dispatch_attempts] + 1,
          next_dispatch_at: Sequel.lit("now() + INTERVAL '1 minute' * LEAST(2 ^ LEAST(dispatch_attempts, 9), 360)")
        )
      end

      private

      def table = @db[Sequel[:integration][:stripe_events]]
    end

    # Starts StripeEventWorkflow (in orchestrator) for a stored event. The
    # workflow id is derived from Stripe's event id and may only be reused
    # after a failure, so each event is applied by at most one successful run.
    class Dispatcher
      WORKFLOW = "StripeEventWorkflow"
      TASK_QUEUE = "jwallet-core"

      def initialize(client) = @client = client

      def self.workflow_id(stripe_event_id) = "stripe-event-#{stripe_event_id}"

      def dispatch(stored)
        @client.start_workflow(
          WORKFLOW, stored.to_input,
          id: self.class.workflow_id(stored.stripe_event_id), task_queue: TASK_QUEUE,
          id_reuse_policy: Temporalio::WorkflowIDReusePolicy::ALLOW_DUPLICATE_FAILED_ONLY
        )
        true
      rescue Temporalio::Error::WorkflowAlreadyStartedError
        false
      end
    end

    # Re-dispatches events that were stored but never applied, for example
    # because Temporal was down when the webhook arrived. An event that keeps
    # failing is tried less and less often, and never given up.
    class Sweeper
      def initialize(store:, dispatcher:, older_than: 300, logger: Jwallet::Telemetry.logger)
        @store = store
        @dispatcher = dispatcher
        @older_than = older_than
        @logger = logger
      end

      def sweep_once
        @store.unapplied(older_than: @older_than).count do |stored|
          @store.dispatched(stored.stripe_event_id)
          @dispatcher.dispatch(stored)
        rescue StandardError => e
          @logger.warn(event: "stripe_event.sweep_failed", stripe_event_id: stored.stripe_event_id,
                       error: e.class.name, message: e.message)
          false
        end
      end
    end
  end
end
