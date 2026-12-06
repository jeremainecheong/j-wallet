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

        created = Fanout.call(WebhookDispatcher.db, event)
        if created.positive?
          WebhookDispatcher.logger.info("event=#{event.event_id} type=#{event.event_type} deliveries=#{created}")
        end
      rescue JSON::ParserError, KeyError, ArgumentError => e
        # A message that can never parse would block the partition forever;
        # log it and move on. Database errors are not rescued, so Karafka
        # pauses and retries the batch.
        position = "#{message.topic}/#{message.partition}@#{message.offset}"
        WebhookDispatcher.logger.error("skipping unreadable message at #{position}: #{e.message}")
      end
    end
  end
end
