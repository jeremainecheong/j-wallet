# frozen_string_literal: true

require "json"
require "time"

module Jwallet
  module WebhookDispatcher
    # One outbox event as published by the changefeed in db/changefeeds.sql.
    # A CDC query changefeed sends the selected columns as a bare JSON object;
    # a plain changefeed wraps them in {"after": ...}. Both are accepted.
    Event = Data.define(:event_id, :event_type, :schema_version, :partition_key, :payload, :created_at, :traceparent) do
      def self.parse(raw)
        return nil if raw.nil? || raw.empty?

        row = JSON.parse(raw)
        row = row["after"] if row.is_a?(Hash) && row.key?("after")
        return nil unless row.is_a?(Hash)

        from_row(row)
      end

      def self.from_row(row)
        row = row.transform_keys(&:to_s)
        payload = row.fetch("payload")
        payload = JSON.parse(payload) if payload.is_a?(String)
        new(
          event_id: row.fetch("event_id").to_s,
          event_type: row.fetch("event_type").to_s,
          schema_version: Integer(row.fetch("schema_version", 1)),
          partition_key: row["partition_key"].to_s,
          payload:,
          created_at: row["created_at"],
          traceparent: row["traceparent"]
        )
      end

      # Merchant-visible events name their merchant at the top of the payload.
      def merchant_id
        id = payload.is_a?(Hash) ? payload["merchant_id"].to_s : ""
        Jwallet::WebhookDispatcher::Event.uuid?(id) ? id.downcase : nil
      end

      def self.uuid?(value) = value.to_s.match?(/\A\h{8}-\h{4}-\h{4}-\h{4}-\h{12}\z/)

      # The JSON body a merchant receives, Stripe-like: the event id is the
      # deduplication key, data is the event's payload. Only an event the
      # merchant asked for as a test carries test_event.
      def to_body(livemode: false, test: false)
        JSON.generate(
          id: event_id, object: "event", type: event_type, schema_version:, livemode:, **(test ? { test_event: true } : {}),
          created: Jwallet::WebhookDispatcher::Event.unix_seconds(created_at), data: payload
        )
      end

      def self.unix_seconds(value)
        case value
        when Time then value.to_i
        when nil then nil
        else Time.parse(value.to_s).to_i
        end
      rescue ArgumentError
        nil
      end
    end
  end
end
