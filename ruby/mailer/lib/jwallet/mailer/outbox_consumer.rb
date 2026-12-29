# frozen_string_literal: true

require "karafka"
require_relative "notifications"

module Jwallet
  module Mailer
    # Reads outbox events from Kafka and queues the emails they call for. The
    # offset is marked only after they are queued; a replay queues nothing.
    class OutboxConsumer < Karafka::BaseConsumer
      def consume
        messages.each do |message|
          handle(message)
          mark_as_consumed(message)
        end
      end

      private

      def handle(message)
        return if message.raw_payload.to_s.empty?

        event = JSON.parse(message.raw_payload)
        event = event["after"] if event.is_a?(Hash) && event.key?("after")
        return unless event.is_a?(Hash)

        queued = Notifications.new(Mailer.db).call(event)
        Mailer.logger.info("event=#{event['event_id']} type=#{event['event_type']} queued=#{queued}") if queued.positive?
      rescue JSON::ParserError, KeyError, ArgumentError, TypeError, Sequel::NoMatchingRow => e
        # An event that can never become an email must not block the partition.
        # Database errors are not rescued: Karafka pauses and retries.
        Mailer.logger.error("skipping event at #{message.topic}/#{message.partition}@#{message.offset}: #{e.class}: #{e.message}")
      end
    end
  end
end
