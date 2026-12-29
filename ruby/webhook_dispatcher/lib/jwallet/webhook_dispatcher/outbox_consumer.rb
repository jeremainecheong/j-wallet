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
        Fanout.call_all(WebhookDispatcher.db, events).tally.each do |event_id, deliveries|
          WebhookDispatcher.logger.info("event=#{event_id} deliveries=#{deliveries}")
        end
        mark_as_consumed(messages.last)
      end

      private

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
        WebhookDispatcher.logger.error("skipping unreadable message at #{position}: #{e.message}")
        nil
      end
    end
  end
end
