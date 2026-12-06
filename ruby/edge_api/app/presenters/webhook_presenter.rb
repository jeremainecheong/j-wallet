# frozen_string_literal: true

# Merchant-facing webhook endpoint and delivery resources.
module WebhookPresenter
  module_function

  def endpoint(endpoint)
    {
      "id" => endpoint.id,
      "object" => "webhook_endpoint",
      "url" => endpoint.url,
      "enabled_events" => endpoint.enabled_events.to_a,
      "status" => endpoint.status,
      "created" => endpoint.created_at&.seconds
    }
  end

  def delivery(delivery)
    {
      "object" => "webhook_delivery",
      "event" => delivery.event_id,
      "webhook_endpoint" => delivery.endpoint_id,
      "event_type" => delivery.event_type,
      "status" => delivery.status,
      "attempts" => delivery.attempts,
      "last_response_status" => delivery.last_response_status.zero? ? nil : delivery.last_response_status,
      "last_error" => delivery.last_error.presence,
      "next_attempt" => (delivery.next_attempt_at&.seconds if delivery.status == "pending"),
      "delivered" => delivery.delivered_at&.seconds,
      "created" => delivery.created_at&.seconds
    }
  end
end
