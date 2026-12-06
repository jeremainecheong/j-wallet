# frozen_string_literal: true

require "json"

module Jwallet
  module Shared
    # Writes an event to integration.outbox. Call it inside the same
    # Db.transaction as the change it describes; a changefeed publishes it.
    module Outbox
      module_function

      def append(conn, topic:, partition_key:, event_type:, payload:, schema_version: 1)
        conn.exec_params(<<~SQL, [topic, partition_key, event_type, schema_version, JSON.generate(payload)]).first.fetch("event_id")
          INSERT INTO integration.outbox (topic, partition_key, event_type, schema_version, payload)
          VALUES ($1, $2, $3, $4, $5::JSONB)
          RETURNING event_id
        SQL
      end
    end
  end
end
