# frozen_string_literal: true

module V1
  # POST /v1/webhook_endpoints, GET /v1/webhook_endpoints,
  # POST /v1/webhook_endpoints/:id/disable, GET /v1/webhook_endpoints/:id/deliveries,
  # POST /v1/webhook_endpoints/:id/resend (event_id).
  #
  # core scopes every call to the authenticated merchant; another merchant's
  # endpoint is reported as missing.
  class WebhookEndpointsController < BaseController
    self.write_permission = "developers.manage"

    def index
      endpoints = webhooks.list_webhook_endpoints(V1::ListWebhookEndpointsRequest.new(merchant_id:), deadline:).endpoints
      render json: { object: "list", url: v1_webhook_endpoints_path, has_more: false,
                     data: endpoints.map { |endpoint| versioned(WebhookPresenter.endpoint(endpoint)) } }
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
      request = V1::ListWebhookDeliveriesRequest.new(merchant_id:, endpoint_id: params[:id].to_s, limit: limit_param)
      list = webhooks.list_webhook_deliveries(request, deadline:).deliveries
      render json: { object: "list", url: deliveries_v1_webhook_endpoint_path(params[:id]), has_more: false,
                     data: list.map { |delivery| versioned(WebhookPresenter.delivery(delivery)) } }
    end

    # Queues another attempt. Safe to repeat: each call only asks for one
    # more delivery, and merchants deduplicate on the event id.
    def resend
      request = V1::ResendWebhookEventRequest.new(merchant_id:, endpoint_id: params[:id].to_s, event_id: required(:event_id))
      render_resource(WebhookPresenter.delivery(webhooks.resend_webhook_event(request, deadline:).delivery))
    end

    private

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

    def limit_param
      return 0 if params[:limit].blank?

      limit = Integer(params[:limit].to_s, 10, exception: false)
      return limit if limit&.between?(1, 100)

      raise api_error(400, "invalid_request_error", "parameter_invalid", "limit must be between 1 and 100", param: "limit")
    end
  end
end
