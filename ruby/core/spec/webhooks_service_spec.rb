# frozen_string_literal: true

require "jwallet/core/webhooks_service"

RSpec.describe Jwallet::Core::WebhooksService, :db do
  def v1 = Jwallet::Core::V1
  def idem(key = SecureRandom.uuid) = v1::IdempotencyContext.new(actor: "spec", key:)

  subject(:service) { described_class.new(db:) }

  let(:merchant_id) { new_merchant }

  def create_endpoint(merchant_id, key: SecureRandom.uuid, events: [])
    service.create_webhook_endpoint(
      v1::CreateWebhookEndpointRequest.new(idempotency: idem(key), merchant_id:, url: "https://shop.example/hooks",
                                           enabled_events: events), nil
    )
  end

  # Pays an order from a wallet, which writes a payment.succeeded event for
  # the merchant to the outbox. Returns that event's id.
  def payment_event(merchant_id)
    order_id = new_order(merchant_id, 500)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: 500))
    db[Sequel[:integration][:outbox]].where(event_type: "payment.succeeded")
                                     .where(Sequel.lit("payload->>'order_id' = ?", order_id)).get(:event_id)
  end

  it "creates an endpoint once per idempotency key and returns its secret only then" do
    key = "hook-#{SecureRandom.hex(4)}"
    first = create_endpoint(merchant_id, key:, events: ["payment.succeeded"])
    again = create_endpoint(merchant_id, key:, events: ["payment.succeeded"])

    expect(first.secret).to start_with("whsec_")
    expect(again).to eq(first)
    stored = [db[Sequel[:integration][:merchant_webhook_endpoints]].where(id: first.endpoint.id).get(:secret),
              db[Sequel[:integration][:idempotency_requests]].where(idem_key: key).get(:response)]
    expect(stored.join).not_to include(first.secret)
    expect(first.endpoint).to have_attributes(status: "enabled", enabled_events: ["payment.succeeded"])
    listed = service.list_webhook_endpoints(v1::ListWebhookEndpointsRequest.new(merchant_id:), nil).endpoints
    expect(listed.map(&:id)).to eq([first.endpoint.id])
  end

  it "rejects invalid URLs and unknown merchants" do
    bad = v1::CreateWebhookEndpointRequest.new(idempotency: idem, merchant_id:, url: "http://shop.example/")
    expect { service.create_webhook_endpoint(bad, nil) }.to raise_error(GRPC::InvalidArgument, /scheme/)
    expect { create_endpoint(SecureRandom.uuid) }.to raise_error(GRPC::NotFound, /merchant/)
  end

  it "resends a merchant's event and lists the delivery" do
    endpoint = create_endpoint(merchant_id).endpoint
    event_id = payment_event(merchant_id)

    delivery = service.resend_webhook_event(
      v1::ResendWebhookEventRequest.new(merchant_id:, endpoint_id: endpoint.id, event_id:), nil
    ).delivery
    expect(delivery).to have_attributes(event_type: "payment.succeeded", status: "pending", attempts: 0)

    listed = service.list_webhook_deliveries(
      v1::ListWebhookDeliveriesRequest.new(merchant_id:, endpoint_id: endpoint.id), nil
    ).deliveries
    expect(listed.map(&:event_id)).to eq([event_id])
  end

  it "retrieves one endpoint and pages its deliveries newest first" do
    endpoint_id = create_endpoint(merchant_id).endpoint.id
    get = v1::GetWebhookEndpointRequest.new(merchant_id:, endpoint_id:)
    expect(service.get_webhook_endpoint(get, nil).endpoint).to have_attributes(id: endpoint_id, status: "enabled")

    events = Array.new(3) { payment_event(merchant_id) }
    events.each do |event_id|
      service.resend_webhook_event(v1::ResendWebhookEventRequest.new(merchant_id:, endpoint_id:, event_id:), nil)
    end
    list = lambda { |**page|
      service.list_webhook_deliveries(v1::ListWebhookDeliveriesRequest.new(merchant_id:, endpoint_id:, limit: 2, **page), nil)
    }
    first = list.call
    rest = list.call(starting_after: first.deliveries.last.event_id)
    expect([first.has_more, rest.has_more]).to eq([true, false])
    expect((first.deliveries.to_a + rest.deliveries.to_a).map(&:event_id)).to eq(events.reverse)
    expect { list.call(starting_after: SecureRandom.uuid) }.to raise_error(GRPC::InvalidArgument, /not delivered/)
  end

  it "hides other merchants' endpoints and events" do
    endpoint = create_endpoint(merchant_id).endpoint
    other = new_merchant
    disable = v1::DisableWebhookEndpointRequest.new(merchant_id: other, endpoint_id: endpoint.id)
    expect { service.disable_webhook_endpoint(disable, nil) }.to raise_error(GRPC::NotFound)

    resend = v1::ResendWebhookEventRequest.new(merchant_id:, endpoint_id: endpoint.id, event_id: payment_event(other))
    expect { service.resend_webhook_event(resend, nil) }.to raise_error(GRPC::FailedPrecondition, /merchant/)
  end

  it "disables an endpoint" do
    endpoint = create_endpoint(merchant_id).endpoint
    disabled = service.disable_webhook_endpoint(
      v1::DisableWebhookEndpointRequest.new(merchant_id:, endpoint_id: endpoint.id), nil
    ).endpoint
    expect(disabled.status).to eq("disabled")
  end

  it "sends a test event and shows the whole delivery, to its own merchant only" do
    endpoint_id = create_endpoint(merchant_id).endpoint.id
    test = v1::SendTestWebhookEventRequest.new(merchant_id:, endpoint_id:, event_type: "order.completed", data_json: '{"a":1}')
    delivery = service.send_test_webhook_event(test, nil).delivery
    expect(delivery).to have_attributes(event_type: "order.completed", status: "pending", test_event: true)

    get = v1::GetWebhookDeliveryRequest.new(merchant_id:, endpoint_id:, event_id: delivery.event_id)
    found = service.get_webhook_delivery(get, nil)
    expect(JSON.parse(found.body)).to include("test_event" => true, "data" => { "a" => 1, "merchant_id" => merchant_id })
    expect(found.attempts).to be_empty

    other = new_merchant
    [%i[send_test_webhook_event SendTestWebhookEventRequest], %i[get_webhook_delivery GetWebhookDeliveryRequest],
     %i[resend_failed_webhook_events ResendFailedWebhookEventsRequest]].each do |call, request|
      expect { service.public_send(call, v1.const_get(request).new(merchant_id: other, endpoint_id:), nil) }
        .to raise_error(GRPC::NotFound)
    end
  end

  it "queues what failed again" do
    endpoint_id = create_endpoint(merchant_id).endpoint.id
    event_id = payment_event(merchant_id)
    service.resend_webhook_event(v1::ResendWebhookEventRequest.new(merchant_id:, endpoint_id:, event_id:), nil)
    db[Sequel[:integration][:merchant_webhook_deliveries]].where(event_id:).update(status: "FAILED")

    summary = service.resend_failed_webhook_events(v1::ResendFailedWebhookEventsRequest.new(merchant_id:, endpoint_id:), nil)
    expect(summary).to have_attributes(count: 1, has_more: false)
    failed = v1::ListWebhookDeliveriesRequest.new(merchant_id:, endpoint_id:, status: "failed")
    expect(service.list_webhook_deliveries(failed, nil).deliveries).to be_empty
  end
end
