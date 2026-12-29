# frozen_string_literal: true

require "json"
require "securerandom"

module Jwallet
  module WebhookDispatcher
    # Sends an endpoint an invented event, so a merchant can see their server
    # answer before a real sale depends on it. It takes the same way out as a
    # real one (the same signature, headers and worker) with two differences:
    # the body says test_event, and it is tried only once.
    module TestEvent
      MAX_DATA = 16_384

      module_function

      # Returns the new delivery's row. data_json is the event's data.
      def call(db, endpoint_id:, event_type:, data_json:)
        type = Endpoints.validate_events!([event_type]).first
        raise Endpoints::InvalidRequest, "a test event needs one event type" if type == "*"

        data = parse(data_json)
        Jwallet::Shared::Db.transaction(db) do
          endpoint = Resend.enabled!(db, endpoint_id)
          event = Event.from_row("event_id" => SecureRandom.uuid, "event_type" => type, "created_at" => Time.now,
                                 "payload" => data.merge("merchant_id" => endpoint[:merchant_id]))
          Fanout.insert(db, [Fanout.row(event, endpoint, test: true)])
          Endpoints.find_delivery(db, endpoint_id, event.event_id)
        end
      end

      def parse(data_json)
        raise Endpoints::InvalidRequest, "the event's data is too large" if data_json.bytesize > MAX_DATA

        data = JSON.parse(data_json)
        raise Endpoints::InvalidRequest, "the event's data must be an object" unless data.is_a?(Hash)

        data
      rescue JSON::ParserError
        raise Endpoints::InvalidRequest, "the event's data must be JSON"
      end
    end
  end
end
