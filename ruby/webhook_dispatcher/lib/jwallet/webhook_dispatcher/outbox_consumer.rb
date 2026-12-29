# frozen_string_literal: true

require "karafka"

module Jwallet
  module WebhookDispatcher
    # Reads outbox events from Kafka and records the deliveries they need.
    # The offset is marked only after Fanout commits the batch, so a crash
    # replays the messages, and Fanout's insert-if-absent makes that a no-op.
    class OutboxConsumer < Karafka::BaseConsumer
      def consume
        events = messages.filter_map { |message| parse(message) }
        started_at = Time.now
        created = Fanout.call_all(WebhookDispatcher.db, events).tally
        events.each { |event| trace(event, created.fetch(event.event_id, 0), started_at) }
        mark_as_consumed(messages.last)
      end

      private

      # The batch is written at once, but each event belongs to the trace of
      # the request that wrote it, so each gets its own span of that work.
      def trace(event, deliveries, started_at)
        parent = Jwallet::Telemetry::Tracing.parent_from("traceparent" => event.traceparent)
        Jwallet::Telemetry::Tracing.in_span("consume #{event.event_type}", kind: :consumer, parent:, started_at:) do |span|
          span.add_attributes("jwallet.event_id" => event.event_id, "jwallet.deliveries" => deliveries)
          next unless deliveries.positive?

          WebhookDispatcher.logger.info(event: "webhook.fanned_out", event_id: event.event_id, event_type: event.event_type,
                                        deliveries:)
        end
      end

      # A message that can never parse would block the partition forever, so it
      # is logged and skipped. Database errors are not rescued: Karafka pauses
      # and retries the batch.
      def parse(message)
        event = Event.parse(message.raw_payload)
        return if event.nil?
        raise ArgumentError, "event_id is not a UUID" unless Event.uuid?(event.event_id)

        event
      rescue JSON::ParserError, KeyError, ArgumentError, TypeError => e
        position = "#{message.topic}/#{message.partition}@#{message.offset}"
        WebhookDispatcher.logger.error(event: "outbox.unreadable_message", position:, error: e.class.name, message: e.message)
        nil
      end
    end
  end
end
