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

      module_function

      def append(db, topic:, partition_key:, event_type:, payload:, schema_version: 1)
        Db.require_transaction!(db)
        db[TABLE].returning(:event_id).insert(
          topic:, partition_key: partition_key.to_s, event_type:, schema_version:,
          payload: Sequel.cast(JSON.generate(payload), :jsonb)
        ).first.fetch(:event_id)
      end
    end
  end
end
