# frozen_string_literal: true

RSpec.describe "Webhook endpoints API", type: :request do
  let(:endpoint_id) { "44444444-4444-4444-8444-444444444444" }
  let(:event_id) { "55555555-5555-4555-8555-555555555555" }

  def grpc_endpoint(status: "enabled")
    PB::WebhookEndpoint.new(id: endpoint_id, merchant_id:, url: "https://shop.example/hooks",
                            enabled_events: ["payment.succeeded"], status:,
                            created_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_000))
  end

  def grpc_delivery(status: "pending")
    PB::WebhookDelivery.new(event_id:, endpoint_id:, event_type: "payment.succeeded", status:, attempts: 2,
                            last_response_status: 500, last_error: "HTTP 500",
                            next_attempt_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_600),
                            created_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_000))
  end

  it "creates an endpoint with the merchant-scoped Idempotency-Key and returns its secret" do
    allow(webhooks_stub).to receive(:create_webhook_endpoint)
      .and_return(PB::CreateWebhookEndpointResponse.new(endpoint: grpc_endpoint, secret: "whsec_abc"))

    post "/v1/webhook_endpoints", params: { url: "https://shop.example/hooks", enabled_events: ["payment.succeeded"] },
                                  headers: auth_headers("Idempotency-Key" => "hook-1")

    expect(response).to have_http_status(:ok)
    expect(json).to eq("id" => endpoint_id, "object" => "webhook_endpoint", "url" => "https://shop.example/hooks",
                       "enabled_events" => ["payment.succeeded"], "status" => "enabled", "livemode" => false,
                       "created" => 1_796_000_000, "secret" => "whsec_abc")
    expect(webhooks_stub).to have_received(:create_webhook_endpoint) do |request, **|
      expect(request.idempotency.to_h).to eq(actor: "merchant:#{merchant_id}", key: "hook-1")
      expect(request.to_h).to include(merchant_id:, url: "https://shop.example/hooks", enabled_events: ["payment.succeeded"])
    end
  end

  it "subscribes to every event by default and requires a url" do
    allow(webhooks_stub).to receive(:create_webhook_endpoint)
      .and_return(PB::CreateWebhookEndpointResponse.new(endpoint: grpc_endpoint, secret: "whsec_abc"))
    post "/v1/webhook_endpoints", params: { url: "https://shop.example/hooks" }, headers: auth_headers
    expect(webhooks_stub).to have_received(:create_webhook_endpoint) do |request, **|
      expect(request.enabled_events.to_a).to eq(["*"])
    end

    post "/v1/webhook_endpoints", headers: auth_headers
    expect(response).to have_http_status(:bad_request)
    expect(json["error"]).to include("code" => "parameter_missing", "param" => "url")
  end

  it "lists endpoints without their secrets" do
    allow(webhooks_stub).to receive(:list_webhook_endpoints)
      .and_return(PB::ListWebhookEndpointsResponse.new(endpoints: [grpc_endpoint]))
    get "/v1/webhook_endpoints", headers: auth_headers
    expect(json).to include("object" => "list", "url" => "/v1/webhook_endpoints", "has_more" => false)
    expect(json["data"].sole).not_to have_key("secret")
  end

  it "disables an endpoint" do
    allow(webhooks_stub).to receive(:disable_webhook_endpoint)
      .and_return(PB::DisableWebhookEndpointResponse.new(endpoint: grpc_endpoint(status: "disabled")))
    post "/v1/webhook_endpoints/#{endpoint_id}/disable", headers: auth_headers
    expect(json["status"]).to eq("disabled")
    expect(webhooks_stub).to have_received(:disable_webhook_endpoint) do |request, **|
      expect(request.to_h).to eq(merchant_id:, endpoint_id:)
    end
  end

  it "lists deliveries and resends an event" do
    allow(webhooks_stub).to receive_messages(
      list_webhook_deliveries: PB::ListWebhookDeliveriesResponse.new(deliveries: [grpc_delivery]),
      resend_webhook_event: PB::ResendWebhookEventResponse.new(delivery: grpc_delivery)
    )

    get "/v1/webhook_endpoints/#{endpoint_id}/deliveries?limit=5", headers: auth_headers
    expect(json["data"].sole).to include("event" => event_id, "status" => "pending", "attempts" => 2,
                                         "last_response_status" => 500, "next_attempt" => 1_796_000_600, "delivered" => nil)
    expect(webhooks_stub).to have_received(:list_webhook_deliveries) { |request, **| expect(request.limit).to eq(5) }

    post "/v1/webhook_endpoints/#{endpoint_id}/resend", params: { event_id: }, headers: auth_headers
    expect(json).to include("object" => "webhook_delivery", "event" => event_id)
    expect(webhooks_stub).to have_received(:resend_webhook_event) do |request, **|
      expect(request.to_h).to eq(merchant_id:, endpoint_id:, event_id:)
    end
  end

  it "retrieves one endpoint, without its secret" do
    allow(webhooks_stub).to receive(:get_webhook_endpoint).and_return(PB::GetWebhookEndpointResponse.new(endpoint: grpc_endpoint))
    get "/v1/webhook_endpoints/#{endpoint_id}", headers: auth_headers
    expect(json).to include("id" => endpoint_id)
    expect(json).not_to have_key("secret")
  end

  it "pages deliveries by event id" do
    allow(webhooks_stub).to receive(:list_webhook_deliveries)
      .and_return(PB::ListWebhookDeliveriesResponse.new(deliveries: [grpc_delivery], has_more: true))
    get "/v1/webhook_endpoints/#{endpoint_id}/deliveries", params: { starting_after: event_id }, headers: auth_headers
    expect(json["has_more"]).to be(true)
    expect(webhooks_stub).to have_received(:list_webhook_deliveries) { |request, **|
      expect(request.starting_after).to eq(event_id)
    }
  end

  it "reports another merchant's endpoint as missing" do
    allow(webhooks_stub).to receive(:resend_webhook_event)
      .and_raise(GRPC::NotFound.new("endpoint not found", { "error-code" => "resource_missing" }))
    post "/v1/webhook_endpoints/#{endpoint_id}/resend", params: { event_id: }, headers: auth_headers
    expect(response).to have_http_status(:not_found)
    expect(json["error"]["code"]).to eq("resource_missing")
  end

  it "sends a test event with the documented example, order.completed unless told otherwise" do
    sent = []
    allow(webhooks_stub).to receive(:send_test_webhook_event) do |request, **|
      sent << request
      PB::SendTestWebhookEventResponse.new(delivery: grpc_delivery)
    end
    post "/v1/webhook_endpoints/#{endpoint_id}/test", headers: auth_headers
    post "/v1/webhook_endpoints/#{endpoint_id}/test", params: { event_type: "dispute.created" }, headers: auth_headers
    expect(response).to have_http_status(:ok)

    expect(sent.map(&:event_type)).to eq(%w[order.completed dispute.created])
    expect(JSON.parse(sent.last.data_json)).to include("reason" => "fraudulent")

    post "/v1/webhook_endpoints/#{endpoint_id}/test", params: { event_type: "order.eaten" }, headers: auth_headers
    expect(response).to have_http_status(:bad_request)
    expect(json["error"]).to include("param" => "event_type")
  end

  it "shows one delivery with its body and every attempt" do
    attempt = PB::WebhookAttempt.new(number: 1, trigger: "automatic", response_status: 0, error: "Net::ReadTimeout",
                                     started_at: Google::Protobuf::Timestamp.new(seconds: 1_796_000_001), duration_ms: 10_000)
    allow(webhooks_stub).to receive(:get_webhook_delivery)
      .and_return(PB::GetWebhookDeliveryResponse.new(delivery: grpc_delivery, body: '{"id":"x"}', attempts: [attempt]))
    get "/v1/webhook_endpoints/#{endpoint_id}/deliveries/#{event_id}", headers: auth_headers
    expect(json).to include("event" => event_id, "body" => '{"id":"x"}')
    expect(json["attempt_log"].sole).to include("response_status" => nil, "error" => "Net::ReadTimeout", "succeeded" => false)
  end

  it "resends everything that failed, and filters deliveries by status" do
    allow(webhooks_stub).to receive_messages(
      resend_failed_webhook_events: PB::ResendFailedWebhookEventsResponse.new(count: 7),
      list_webhook_deliveries: PB::ListWebhookDeliveriesResponse.new
    )
    post "/v1/webhook_endpoints/#{endpoint_id}/resend_failed", headers: auth_headers
    expect(json).to eq("object" => "webhook_resend", "count" => 7, "has_more" => false)

    get "/v1/webhook_endpoints/#{endpoint_id}/deliveries?status=failed", headers: auth_headers
    expect(webhooks_stub).to have_received(:list_webhook_deliveries) { |request, **| expect(request.status).to eq("failed") }
    get "/v1/webhook_endpoints/#{endpoint_id}/deliveries?status=lost", headers: auth_headers
    expect(response).to have_http_status(:bad_request)
  end
end
