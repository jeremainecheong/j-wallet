# frozen_string_literal: true

require "json"

module Jwallet
  module Demo
    # Stripe's events about the past. History is written without webhooks, so
    # the bridge's search for events that Stripe failed to deliver would find
    # days of them and apply them all to a world where they already happened.
    class StripePost
      EVENTS = Sequel[:integration][:stripe_events]
      BACKFILLS = Sequel[:integration][:stripe_event_backfills]
      # A little more than the bridge looks back on its first search.
      LOOK_BACK = 4 * 24 * 60 * 60
      PLATFORM = "platform"

      def initialize(admin, stripe)
        @admin = admin
        @stripe = stripe
      end

      # Nothing to search for while history is still being written. The bridge
      # moves the mark back each time it looks, so this is repeated.
      def hold = mark(Time.now + (24 * 60 * 60))

      # Files the past's events as delivered and applied, all but those in
      # `except`, and lets the bridge search from here on.
      def file(except: [])
        now = Time.now
        events = @stripe.all("events", { created: { gte: (now - LOOK_BACK).to_i } }).reject { except.include?(it["id"]) }
        events.each_slice(200) { |some| @admin[EVENTS].insert_conflict.multi_insert(some.map { |event| row(event) }) }
        mark(now)
      end

      private

      def row(event)
        at = Time.at(event["created"])
        { stripe_event_id: event["id"], type: event["type"], object_id: event.dig("data", "object", "id").to_s,
          payload: Sequel.cast(JSON.generate(event), :jsonb), received_at: at, applied_at: at }
      end

      def mark(time)
        row = { checked_through: time, updated_at: Time.now }
        @admin[BACKFILLS].insert_conflict(target: :scope, update: row).insert(scope: PLATFORM, **row)
      end
    end
  end
end
