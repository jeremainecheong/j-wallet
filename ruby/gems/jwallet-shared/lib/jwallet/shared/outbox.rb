# frozen_string_literal: true

require "json"
require "sequel"
require_relative "events"

module Jwallet
  module Shared
    # Writes an event to integration.outbox. Call it inside the same
    # Db.transaction as the change it describes; a changefeed publishes it
    # to Kafka by topic (ADR 0002).
    #
    # Every event is held against its schema first (Events). One that does not
    # fit must not reach its readers, and must not stop the payment it tells
    # of either. So it is written under a topic no changefeed publishes, and
    # core's bin/held-events sends it on once it is put right (ADR 0026).
    # Where EVENT_SHAPES=strict, as in specs, it raises instead.
    module Outbox
      TABLE = Sequel[:integration][:outbox]
      HELD = "held:"

      class Misfit < StandardError; end

      class << self
        # Called with topic:, event_type: and problems: for an event that is
        # held. jwallet-telemetry logs and counts it.
        attr_accessor :on_held

        # Returns the current trace as a W3C traceparent, or nil. Stored beside
        # the event so its consumers continue the same trace; it is never part
        # of the payload merchants see. jwallet-telemetry sets it.
        attr_writer :trace_context

        def traceparent = @trace_context&.call
      end

      module_function

      def append(db, topic:, partition_key:, event_type:, payload:, schema_version: 1)
        Db.require_transaction!(db)
        db[TABLE].returning(:event_id).insert(row(topic:, partition_key:, event_type:, payload:, schema_version:))
                 .first.fetch(:event_id)
      end

      # The INSERT for one event, for a caller that writes it in the same
      # statement as other rows (Ledger.post's with:). Same transaction rule.
      def insert_sql(db, topic:, partition_key:, event_type:, payload:, schema_version: 1)
        db[TABLE].insert_sql(row(topic:, partition_key:, event_type:, payload:, schema_version:))
      end

      COLUMNS = { topic: "STRING", partition_key: "STRING", event_type: "STRING", schema_version: "INT4", payload: "JSONB",
                  traceparent: "STRING" }.freeze

      # One INSERT for many events, each a Hash as for insert_sql that may also
      # say which request's traceparent it belongs to.
      def insert_all_sql(db, events)
        rows = events.map do |event|
          about = { event_type: event[:event_type], schema_version: event.fetch(:schema_version, 1), payload: event[:payload] }
          [published(topic: event[:topic], **about), event[:partition_key].to_s, *about.values_at(:event_type, :schema_version),
           JSON.generate(event[:payload]), event[:traceparent]]
        end
        Bulk.insert_sql(db, TABLE, COLUMNS, rows)
      end

      def row(topic:, partition_key:, event_type:, payload:, schema_version:)
        topic = published(topic:, event_type:, payload:, schema_version:)
        { topic:, partition_key: partition_key.to_s, event_type:, schema_version:,
          payload: Sequel.cast(JSON.generate(payload), :jsonb), traceparent: Outbox.traceparent }
      end

      # The topic to write the event under.
      def published(topic:, event_type:, payload:, schema_version:)
        problems = Events.problems(topic:, event_type:, value: payload, schema_version:)
        return topic if problems.empty?
        raise Misfit, "#{event_type}: #{problems.join('; ')}" if ENV["EVENT_SHAPES"] == "strict"

        Outbox.on_held&.call(topic:, event_type:, problems:)
        "#{HELD}#{topic}"
      end
      private_class_method :row, :published
    end
  end
end
