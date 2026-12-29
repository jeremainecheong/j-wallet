# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Turns one outbox event into one pending delivery per subscribed endpoint.
    # Insertion is keyed by (event_id, endpoint_id), so a redelivered Kafka
    # message adds nothing: the consumer can commit its offset only after
    # this returns, and a crash in between is harmless.
    module Fanout
      module_function

      # Returns the number of deliveries created (0 for events no merchant
      # should see, and for duplicates).
      def call(db, event)
        merchant_id = event.merchant_id
        return 0 unless merchant_id

        Jwallet::Shared::Db.transaction(db) do
          Endpoints.subscribed(db, merchant_id:, event_type: event.event_type)
                   .sum { |endpoint| enqueue(db, event, endpoint) }
        end
      end

      # Inserts a pending delivery unless one exists. Returns 1 or 0. Must run
      # inside the caller's transaction.
      def enqueue(db, event, endpoint, trigger: "AUTOMATIC")
        Jwallet::Shared::Db.require_transaction!(db)
        db[Tables::DELIVERIES].insert_conflict(target: %i[event_id endpoint_id]).returning(:event_id).insert(
          event_id: event.event_id, endpoint_id: endpoint[:id], merchant_id: endpoint[:merchant_id],
          event_type: event.event_type, body: event.to_body, pending_trigger: trigger, traceparent: event.traceparent
        ).size
      end
    end
  end
end
