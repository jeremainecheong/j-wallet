# frozen_string_literal: true

module V1
  # POST /v1/webhook_endpoints, GET /v1/webhook_endpoints, GET /v1/webhook_endpoints/:id,
  # POST /v1/webhook_endpoints/:id/disable, GET /v1/webhook_endpoints/:id/deliveries,
  # GET /v1/webhook_endpoints/:id/deliveries/:event_id,
  # POST /v1/webhook_endpoints/:id/resend (event_id), .../resend_failed and .../test (event_type).
  #
  # core scopes every call to the authenticated merchant; another merchant's
  # endpoint is reported as missing.
  class WebhookEndpointsController < BaseController
    self.write_permission = "developers.manage"

    DELIVERY_STATUSES = %w[pending succeeded failed cancelled].freeze

    def index
      endpoints = webhooks.list_webhook_endpoints(V1::ListWebhookEndpointsRequest.new(merchant_id:), deadline:).endpoints
      render_list(v1_webhook_endpoints_path, endpoints.map { |endpoint| WebhookPresenter.endpoint(endpoint) })
    end

    def show
      request = V1::GetWebhookEndpointRequest.new(merchant_id:, endpoint_id: params[:id].to_s)
      render_resource(WebhookPresenter.endpoint(webhooks.get_webhook_endpoint(request, deadline:).endpoint))
    end

    # The response carries the signing secret; no later call returns it.
    def create
      request = V1::CreateWebhookEndpointRequest.new(idempotency:, merchant_id:, url: required(:url),
                                                     enabled_events: enabled_events_param)
      created = webhooks.create_webhook_endpoint(request, deadline:)
      render_resource(WebhookPresenter.endpoint(created.endpoint).merge("secret" => created.secret))
    end

    def disable
      request = V1::DisableWebhookEndpointRequest.new(merchant_id:, endpoint_id: params[:id].to_s)
      render_resource(WebhookPresenter.endpoint(webhooks.disable_webhook_endpoint(request, deadline:).endpoint))
    end

    def deliveries
      status_param!
      # NOT_FOUND here is the endpoint, so only INVALID_ARGUMENT means a bad cursor.
      page = paged(cursor_errors: [GRPC::InvalidArgument]) do |cursor|
        webhooks.list_webhook_deliveries(
          V1::ListWebhookDeliveriesRequest.new(merchant_id:, endpoint_id: params[:id].to_s, status: params[:status].to_s,
                                               **cursor),
          deadline:
        )
      end
      render_list(deliveries_v1_webhook_endpoint_path(params[:id]),
                  page.deliveries.map { |delivery| WebhookPresenter.delivery(delivery) }, has_more: page.has_more)
    end

    # Queues another attempt. Safe to repeat: each call only asks for one
    # more delivery, and merchants deduplicate on the event id.
    def resend
      request = V1::ResendWebhookEventRequest.new(merchant_id:, endpoint_id: params[:id].to_s, event_id: required(:event_id))
      render_resource(WebhookPresenter.delivery(webhooks.resend_webhook_event(request, deadline:).delivery))
    end

    # Once the merchant's server is back: queues what ran out of attempts.
    def resend_failed
      request = V1::ResendFailedWebhookEventsRequest.new(merchant_id:, endpoint_id: params[:id].to_s)
      queued = webhooks.resend_failed_webhook_events(request, deadline:)
      render_resource({ "object" => "webhook_resend", "count" => queued.count, "has_more" => queued.has_more })
    end

    def test
      type = params[:event_type].presence&.to_s || "order.completed"
      data = SampleEvents.data(type) or
        raise api_error(400, "invalid_request_error", "parameter_invalid", "event_type is not one jwallet sends",
                        param: "event_type")
      request = V1::SendTestWebhookEventRequest.new(merchant_id:, endpoint_id: params[:id].to_s, event_type: type,
                                                    data_json: JSON.generate(data))
      render_resource(WebhookPresenter.delivery(webhooks.send_test_webhook_event(request, deadline:).delivery))
    end

    def delivery
      request = V1::GetWebhookDeliveryRequest.new(merchant_id:, endpoint_id: params[:id].to_s, event_id: params[:event_id].to_s)
      render_resource(WebhookPresenter.detail(webhooks.get_webhook_delivery(request, deadline:)))
    end

    private

    def status_param!
      return if params[:status].blank? || DELIVERY_STATUSES.include?(params[:status])

      raise api_error(400, "invalid_request_error", "parameter_invalid",
                      "status must be one of #{DELIVERY_STATUSES.join(', ')}", param: "status")
    end

    def webhooks = CoreClient.webhooks
    def deadline = CoreClient.deadline

    def required(name)
      value = params[name].to_s
      return value if value.present?

      raise api_error(400, "invalid_request_error", "parameter_missing", "#{name} is required", param: name.to_s)
    end

    # enabled_events[]=payment.succeeded&enabled_events[]=order.completed,
    # or a JSON array. Defaults to every event.
    def enabled_events_param
      events = params[:enabled_events]
      return ["*"] if events.blank?
      return Array(events).map(&:to_s) if events.is_a?(Array) || events.is_a?(String)

      raise api_error(400, "invalid_request_error", "parameter_invalid", "enabled_events must be a list", param: "enabled_events")
    end
  end
end
