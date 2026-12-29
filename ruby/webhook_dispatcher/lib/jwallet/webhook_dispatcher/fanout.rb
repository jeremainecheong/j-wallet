# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Turns outbox events into one pending delivery per subscribed endpoint.
    # Insertion is keyed by (event_id, endpoint_id), so a redelivered Kafka
    # message adds nothing: the consumer can commit its offset only after
    # this returns, and a crash in between is harmless.
    module Fanout
      module_function

      # Returns the number of deliveries created (0 for events no merchant
      # should see, and for duplicates).
      def call(db, event) = call_all(db, [event]).size

      # Fans out a batch in two statements however many events it holds.
      # Returns the event id of each delivery created.
      def call_all(db, events)
        events = events.select(&:merchant_id)
        return [] if events.empty?

        Jwallet::Shared::Db.transaction(db) do
          endpoints = Endpoints.enabled(db, events.map(&:merchant_id).uniq).group_by { it[:merchant_id] }
          rows = events.flat_map do |event|
            endpoints.fetch(event.merchant_id, []).select { Endpoints.wants?(it, event.event_type) }
                     .map { |endpoint| row(event, endpoint) }
          end
          rows.empty? ? [] : insert(db, rows)
        end
      end

      # Inserts a pending delivery unless one exists. Returns 1 or 0. Must run
      # inside the caller's transaction.
      def enqueue(db, event, endpoint, trigger: "AUTOMATIC")
        Jwallet::Shared::Db.require_transaction!(db)
        insert(db, [row(event, endpoint, trigger:)]).size
      end

      def insert(db, rows)
        db[Tables::DELIVERIES].insert_conflict(target: %i[event_id endpoint_id]).returning(:event_id)
                              .multi_insert_sql(rows.first.keys, rows.map(&:values))
                              .flat_map { |sql| db.fetch(sql).select_map(:event_id) }
      end

      def row(event, endpoint, trigger: "AUTOMATIC", test: false)
        { event_id: event.event_id, endpoint_id: endpoint[:id], merchant_id: endpoint[:merchant_id],
          event_type: event.event_type, test:, pending_trigger: trigger,
          body: event.to_body(livemode: endpoint[:livemode], test:), traceparent: event.traceparent }
      end
    end
  end
end
