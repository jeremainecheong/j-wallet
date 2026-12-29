# frozen_string_literal: true

require "time"
require "jwallet/webhook_dispatcher"
require_relative "grpc_support"

module Jwallet
  module Core
    # gRPC transport for merchant webhook endpoints. The rules live in the
    # webhook_dispatcher library, which also sends the deliveries; core only
    # scopes every call to the calling merchant and makes create idempotent.
    class WebhooksService < Jwallet::Core::V1::WebhookEndpointsService::Service
      include GrpcSupport

      WD = Jwallet::WebhookDispatcher

      def initialize(db: Core.db)
        super()
        @db = WD.prepare(db)
      end

      def create_webhook_endpoint(request, _call)
        handle do
          params = { merchant_id: request.merchant_id, url: request.url, enabled_events: events(request) }
          result = Jwallet::Shared::Db.transaction(@db) do
            Idempotency.run(@db, **idempotency(request), operation: "webhook_endpoints.create", params:) do
              ::Billing.require_within_limit!(@db, ::Billing.account_id_for(@db, params[:merchant_id]), "webhook_endpoints",
                                              WD::Endpoints.active_count(@db, merchant_id: params[:merchant_id]))
              livemode = @db[Sequel[:onboarding][:merchants]].where(id: params[:merchant_id]).get(:mode) == "LIVE"
              endpoint = WD::Endpoints.create(@db, livemode:, **params)
              # Kept for replays, so the secret is encrypted here too.
              endpoint.merge("created_at" => endpoint.fetch("created_at").utc.iso8601(6),
                             "secret" => WD::Endpoints.seal(endpoint["id"], endpoint["secret"]))
            end
          end
          secret = WD::Endpoints.reveal(result["id"], result["secret"])
          V1::CreateWebhookEndpointResponse.new(endpoint: endpoint_proto(result), secret:)
        end
      end

      def get_webhook_endpoint(request, _call)
        handle { V1::GetWebhookEndpointResponse.new(endpoint: endpoint_proto(WD::Endpoints.to_h(owned!(request)))) }
      end

      def list_webhook_endpoints(request, _call)
        handle do
          endpoints = WD::Endpoints.list(@db, merchant_id: merchant_id!(request))
          V1::ListWebhookEndpointsResponse.new(endpoints: endpoints.map { endpoint_proto(it) })
        end
      end

      def disable_webhook_endpoint(request, _call)
        handle do
          owned!(request)
          V1::DisableWebhookEndpointResponse.new(endpoint: endpoint_proto(WD::Endpoints.disable(@db, request.endpoint_id)))
        end
      end

      def list_webhook_deliveries(request, _call)
        handle do
          endpoint = owned!(request)
          limit = request.limit.zero? ? 20 : request.limit
          rows, has_more = WD::Endpoints.deliveries(@db, endpoint[:id], limit:, starting_after: request.starting_after,
                                                                        status: request.status)
          V1::ListWebhookDeliveriesResponse.new(deliveries: rows.map { delivery_proto(it) }, has_more:)
        end
      end

      def resend_webhook_event(request, _call)
        handle do
          endpoint = owned!(request)
          WD::Resend.call(@db, event_id: request.event_id, endpoint_id: endpoint[:id])
          row = WD::Endpoints.find_delivery(@db, endpoint[:id], request.event_id)
          V1::ResendWebhookEventResponse.new(delivery: delivery_proto(row))
        end
      end

      def resend_failed_webhook_events(request, _call)
        handle do
          count, has_more = WD::Resend.all_failed(@db, endpoint_id: owned!(request)[:id])
          V1::ResendFailedWebhookEventsResponse.new(count:, has_more:)
        end
      end

      def send_test_webhook_event(request, _call)
        handle do
          row = WD::TestEvent.call(@db, endpoint_id: owned!(request)[:id], event_type: request.event_type,
                                        data_json: request.data_json)
          V1::SendTestWebhookEventResponse.new(delivery: delivery_proto(row))
        end
      end

      def get_webhook_delivery(request, _call)
        handle do
          row, attempts = WD::Endpoints.delivery!(@db, owned!(request)[:id], request.event_id)
          V1::GetWebhookDeliveryResponse.new(delivery: delivery_proto(row), body: row[:body],
                                             attempts: attempts.map { attempt_proto(it) })
        end
      end

      private

      def merchant_id!(request)
        raise ArgumentError, "merchant_id must be a UUID" unless WD::Event.uuid?(request.merchant_id)

        request.merchant_id
      end

      def owned!(request)
        WD::Endpoints.find_owned!(@db, merchant_id: request.merchant_id, endpoint_id: request.endpoint_id)
      end

      def events(request)
        request.enabled_events.empty? ? ["*"] : request.enabled_events.to_a
      end

      def endpoint_proto(endpoint)
        V1::WebhookEndpoint.new(
          id: endpoint.fetch("id"), merchant_id: endpoint.fetch("merchant_id"), url: endpoint.fetch("url"),
          enabled_events: endpoint.fetch("enabled_events"), status: endpoint.fetch("status").downcase,
          livemode: endpoint["livemode"] || false, # absent in answers kept before 0400
          created_at: timestamp(endpoint.fetch("created_at"))
        )
      end

      def delivery_proto(row)
        V1::WebhookDelivery.new(
          event_id: row[:event_id], endpoint_id: row[:endpoint_id], event_type: row[:event_type],
          status: row[:status].downcase, attempts: row[:attempts], last_response_status: row[:last_response_status].to_i,
          last_error: row[:last_error].to_s, next_attempt_at: timestamp(row[:next_attempt_at]),
          delivered_at: timestamp(row[:delivered_at]), created_at: timestamp(row[:created_at]),
          test_event: row[:test]
        )
      end

      def attempt_proto(row)
        V1::WebhookAttempt.new(
          number: row[:attempt], trigger: row[:trigger].downcase, succeeded: row[:outcome] == "SUCCEEDED",
          response_status: row[:response_status].to_i, response_body: row[:response_body].to_s, error: row[:error].to_s,
          started_at: timestamp(row[:started_at]), duration_ms: row[:duration_ms]
        )
      end

      def timestamp(value)
        return nil if value.nil?

        time = value.is_a?(Time) ? value : Time.iso8601(value.to_s)
        Google::Protobuf::Timestamp.new(seconds: time.to_i, nanos: time.nsec)
      end
    end
  end
end
