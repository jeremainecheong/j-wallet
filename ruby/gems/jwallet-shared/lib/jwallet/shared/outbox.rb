# frozen_string_literal: true

require "json"
require "sequel"

module Jwallet
  module Shared
    # Writes an event to integration.outbox. Call it inside the same
    # Db.transaction as the change it describes; a changefeed publishes it
    # to Kafka by topic (ADR 0002).
    module Outbox
      TABLE = Sequel[:integration][:outbox]

      class << self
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
          [event[:topic], event[:partition_key].to_s, event[:event_type], event.fetch(:schema_version, 1),
           JSON.generate(event[:payload]), event[:traceparent]]
        end
        Bulk.insert_sql(db, TABLE, COLUMNS, rows)
      end

      def row(topic:, partition_key:, event_type:, payload:, schema_version:)
        { topic:, partition_key: partition_key.to_s, event_type:, schema_version:,
          payload: Sequel.cast(JSON.generate(payload), :jsonb), traceparent: Outbox.traceparent }
      end
      private_class_method :row
    end
  end
end
