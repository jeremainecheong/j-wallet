# frozen_string_literal: true

require "karafka"

module Jwallet
  module WebhookDispatcher
    # Reads outbox events from Kafka and records the deliveries they need.
    # The offset is marked only after Fanout commits, so a crash replays the
    # message, and Fanout's insert-if-absent makes the replay a no-op.
    class OutboxConsumer < Karafka::BaseConsumer
      def consume
        messages.each do |message|
          handle(message)
          mark_as_consumed(message)
        end
      end

      private

      def handle(message)
        event = Event.parse(message.raw_payload)
        return if event.nil?

        fan_out(event)
      rescue JSON::ParserError, KeyError, ArgumentError => e
        # A message that can never parse would block the partition forever;
        # log it and move on. Database errors are not rescued, so Karafka
        # pauses and retries the batch.
        position = "#{message.topic}/#{message.partition}@#{message.offset}"
        WebhookDispatcher.logger.error(event: "outbox.unreadable_message", position:, error: e.class.name, message: e.message)
      end

      # Continues the trace of the request that wrote the event.
      def fan_out(event)
        parent = Jwallet::Telemetry::Tracing.parent_from("traceparent" => event.traceparent)
        Jwallet::Telemetry::Tracing.in_span("consume #{event.event_type}", kind: :consumer, parent:) do |span|
          span.set_attribute("jwallet.event_id", event.event_id)
          created = Fanout.call(WebhookDispatcher.db, event)
          span.set_attribute("jwallet.deliveries", created)
          next unless created.positive?

          WebhookDispatcher.logger.info(event: "webhook.fanned_out", event_id: event.event_id, event_type: event.event_type,
                                        deliveries: created)
        end
      end
    end
  end
end
