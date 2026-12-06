# frozen_string_literal: true

require "json"
require "rack"
require "stripe"

module Jwallet
  module StripeBridge
    # Receives Stripe webhooks. It only verifies the signature and stores the
    # event once by Stripe's event id; workflows apply business effects later.
    # Answering 2xx quickly matters more than doing work here.
    class WebhookApp
      def initialize(store:, secret: ENV.fetch("STRIPE_WEBHOOK_SECRET"))
        @secret = secret
        @store = store
      end

      def call(env)
        req = Rack::Request.new(env)
        return [200, { "content-type" => "text/plain" }, ["ok"]] if req.get? && req.path_info == "/healthz"
        return [404, {}, []] unless req.post? && req.path_info == "/stripe/webhooks"

        payload = req.body.read
        event = Stripe::Webhook.construct_event(payload, env["HTTP_STRIPE_SIGNATURE"].to_s, @secret)
        first_time = @store.record(event_id: event.id, type: event.type, object_id: event.data.object.id, payload:)
        [200, { "content-type" => "application/json" }, [JSON.generate(received: true, duplicate: !first_time)]]
      rescue Stripe::SignatureVerificationError, JSON::ParserError
        [400, { "content-type" => "application/json" }, [JSON.generate(error: "invalid signature or payload")]]
      end
    end

    # Inserts into integration.stripe_events. Returns false for a duplicate.
    class EventStore
      def initialize(conn) = @conn = conn

      def record(event_id:, type:, object_id:, payload:)
        result = @conn.exec_params(<<~SQL, [event_id, type, object_id, payload])
          INSERT INTO integration.stripe_events (stripe_event_id, type, object_id, payload)
          VALUES ($1, $2, $3, $4::JSONB)
          ON CONFLICT (stripe_event_id) DO NOTHING
        SQL
        result.cmd_tuples == 1
      end
    end
  end
end
