# frozen_string_literal: true

require "json"
require "logger"
require "stripe"
require_relative "webhook_app"

module Jwallet
  module StripeBridge
    # Fetches the events Stripe never managed to deliver. Stripe retries a
    # webhook for up to three days and may disable an endpoint that keeps
    # failing, and some events (a new dispute, a refund the bank sent back) are
    # the only way J-Wallet learns of them. Every run compares Stripe's own
    # event list with integration.stripe_events from where the last run ended,
    # stores what is missing and dispatches it like a webhook.
    #
    # Covers the platform account. Events of connected accounts are not in its
    # list; the workflows that wait for those also poll Stripe.
    class EventBackfill
      # The families orchestrator's StripeEvents routes for the platform account.
      TYPES = %w[payment_intent. charge.dispute. refund. identity.verification_session.].freeze
      SCOPE = "platform"
      # Where the first run starts.
      FIRST_LOOK_BACK = 3 * 24 * 3600
      # Runs overlap, because Stripe may list an event a little after creating it.
      OVERLAP = 3600

      # grace: events younger than this many seconds are left to their webhook.
      def initialize(db:, store:, dispatcher:, client: StripeBridge.client, grace: 300, logger: Logger.new($stdout))
        @db = db
        @store = store
        @dispatcher = dispatcher
        @client = client
        @grace = grace
        @logger = logger
      end

      # Returns how many events were missing.
      def run_once(now: Time.now)
        through = now - @grace
        missing = missing_between((checked_through || (through - FIRST_LOOK_BACK)) - OVERLAP, through)
        # Stripe lists newest first; apply in the order things happened.
        added = missing.reverse.count { |event| add(event) }
        remember(through)
        added
      end

      private

      def missing_between(from, to)
        missing = []
        page = @client.v1.events.list({ created: { gte: from.to_i, lte: to.to_i }, limit: 100 })
        until page.data.empty?
          events = page.data.select { |event| event.type.start_with?(*TYPES) }
          known = @store.known(events.map(&:id))
          missing.concat(events.reject { |event| known.include?(event.id) })
          page = page.next_page
        end
        missing
      end

      def add(event)
        stored = StoredEvent.from_stripe(event)
        return false unless @store.record(stored, payload: JSON.generate(event.to_hash), source: "backfill")

        dispatch(stored)
        true
      end

      # Stored is enough: the sweeper dispatches again what fails here.
      def dispatch(stored)
        @dispatcher.dispatch(stored)
      rescue StandardError => e
        @logger.warn("backfilled event #{stored.stripe_event_id} not dispatched: #{e.class}: #{e.message}")
      end

      def checked_through = progress.where(scope: SCOPE).get(:checked_through)

      def remember(through)
        row = { scope: SCOPE, checked_through: through, updated_at: Sequel::CURRENT_TIMESTAMP }
        progress.insert_conflict(target: :scope, update: row.except(:scope)).insert(row)
      end

      def progress = @db[Sequel[:integration][:stripe_event_backfills]]
    end
  end
end
