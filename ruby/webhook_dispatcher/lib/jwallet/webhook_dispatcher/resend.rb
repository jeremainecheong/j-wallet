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

      module_function

      def call(db, event_id:, endpoint_id:)
        raise Endpoints::NotFound, "event #{event_id} not found" unless Event.uuid?(event_id)

        Jwallet::Shared::Db.transaction(db) do
          endpoint = Endpoints.find!(db, endpoint_id)
          raise NotAllowed, "endpoint #{endpoint_id} is disabled" unless endpoint[:status] == "ENABLED"

          delivery = db[Tables::DELIVERIES].where(event_id:, endpoint_id:).for_update.first
          if delivery
            db[Tables::DELIVERIES].where(event_id:, endpoint_id:)
                                  .update(status: "PENDING", pending_trigger: "RESEND",
                                          next_attempt_at: Sequel::CURRENT_TIMESTAMP)
          else
            Fanout.enqueue(db, outbox_event!(db, event_id, endpoint), endpoint, trigger: "RESEND")
          end
          { "event_id" => event_id, "endpoint_id" => endpoint_id, "status" => "PENDING" }
        end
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
