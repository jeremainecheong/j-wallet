# frozen_string_literal: true

module Jwallet
  module WebhookDispatcher
    # Sends an event to an endpoint again, on request from the merchant or an
    # operator. Works whatever the delivery's state, including deliveries that
    # already succeeded or gave up, and for endpoints added after the event
    # (the body is then rebuilt from the outbox row). The next worker pass
    # sends it as a new attempt marked RESEND.
    module Resend
      class NotAllowed < StandardError; end

      QUEUED = { status: "PENDING", pending_trigger: "RESEND", next_attempt_at: Sequel::CURRENT_TIMESTAMP }.freeze

      module_function

      def call(db, event_id:, endpoint_id:)
        raise Endpoints::NotFound, "event #{event_id} not found" unless Event.uuid?(event_id)

        Jwallet::Shared::Db.transaction(db) do
          endpoint = enabled!(db, endpoint_id)
          delivery = db[Tables::DELIVERIES].where(event_id:, endpoint_id:).for_update.first
          if delivery
            db[Tables::DELIVERIES].where(event_id:, endpoint_id:).update(QUEUED)
          else
            Fanout.enqueue(db, outbox_event!(db, event_id, endpoint), endpoint, trigger: "RESEND")
          end
          { "event_id" => event_id, "endpoint_id" => endpoint_id, "status" => "PENDING" }
        end
      end

      BATCH = 1000

      # Queues the endpoint's failed deliveries, oldest first, after its server
      # was away for days. Tests stay as they are. Returns [count, has_more].
      def all_failed(db, endpoint_id:, limit: BATCH)
        Jwallet::Shared::Db.transaction(db) do
          enabled!(db, endpoint_id)
          failed = db[Tables::DELIVERIES].where(endpoint_id:, status: "FAILED", test: false)
          ids = failed.order(:created_at).limit(limit + 1).for_update.select_map(:event_id)
          queued = ids.first(limit)
          failed.where(event_id: queued).update(QUEUED) if queued.any?
          [queued.size, ids.size > limit]
        end
      end

      def enabled!(db, endpoint_id)
        endpoint = Endpoints.find!(db, endpoint_id)
        raise NotAllowed, "endpoint #{endpoint_id} is disabled" unless endpoint[:status] == "ENABLED"

        endpoint
      end

      def outbox_event!(db, event_id, endpoint)
        row = db[Tables::OUTBOX].where(event_id:).first or raise Endpoints::NotFound, "event #{event_id} not found"
        event = Event.from_row(row)
        unless event.merchant_id == endpoint[:merchant_id]
          raise NotAllowed,
                "event #{event_id} does not belong to this endpoint's merchant"
        end

        event
      end
    end
  end
end
