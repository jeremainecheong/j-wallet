# frozen_string_literal: true

RSpec.describe Jwallet::WebhookDispatcher::TestEvent, :db do
  let(:endpoint) { new_endpoint(events: ["refund.succeeded"], url: "https://merchant.example/hooks") }
  let(:id) { endpoint["id"] }

  def send_test(type: "order.completed", data: { "order" => { "id" => "o1" } }, to: id)
    described_class.call(db, endpoint_id: to, event_type: type, data_json: JSON.generate(data))
  end

  # The read lets the new row's lock go first (see delivery_worker_spec).
  def deliver(status: 200)
    db[wd::Tables::DELIVERIES].select_map(:status)
    stub_request(:post, "https://merchant.example/hooks").to_return(status:, body: "thanks")
    sender = wd::HttpSender.new(allow_private_hosts: true, resolver: ->(_) { ["192.0.2.1"] })
    wd::DeliveryWorker.new(db:, config: test_config, sender:).work_once
  end

  it "sends an invented event signed like a real one, whatever the endpoint subscribes to" do
    row = send_test
    deliver

    body = JSON.parse(row[:body])
    expect(body).to include("type" => "order.completed", "test_event" => true, "livemode" => false,
                            "data" => { "order" => { "id" => "o1" }, "merchant_id" => endpoint["merchant_id"] })
    signed = lambda { |request|
      wd::Signature.verify!(request.body, request.headers["Jwallet-Signature"], endpoint["secret"])
    }
    expect(a_request(:post, "https://merchant.example/hooks").with(&signed)).to have_been_made.once
    delivered, attempts = wd::Endpoints.delivery!(db, id, row[:event_id])
    expect(delivered).to include(status: "SUCCEEDED", test: true)
    expect(only(attempts)).to include(response_status: 200, response_body: "thanks")
  end

  it "is tried once, and is not among the failed ones to send again" do
    row = send_test
    deliver(status: 500)
    expect(delivery(row[:event_id], id)).to include(status: "FAILED", attempts: 1)
    expect(wd::Resend.all_failed(db, endpoint_id: id)).to eq([0, false])
  end

  it "refuses disabled endpoints, unknown shapes and oversized data" do
    expect { send_test(type: "*") }.to raise_error(wd::Endpoints::InvalidRequest, /one event type/)
    expect { send_test(data: [1]) }.to raise_error(wd::Endpoints::InvalidRequest, /object/)
    expect { send_test(data: { "x" => "y" * 20_000 }) }.to raise_error(wd::Endpoints::InvalidRequest, /large/)
    wd::Endpoints.disable(db, id)
    expect { send_test }.to raise_error(wd::Resend::NotAllowed)
  end

  it "queues everything that failed again, a batch at a time" do
    all = new_endpoint(merchant_id: endpoint["merchant_id"])
    events = Array.new(3) { outbox_event(merchant_id: endpoint["merchant_id"]) }
    wd::Fanout.call_all(db, events)
    admin_db[wd::Tables::DELIVERIES].where(endpoint_id: all["id"]).update(status: "FAILED", attempts: 20)

    expect(wd::Endpoints.deliveries(db, all["id"], status: "failed").first.size).to eq(3)
    expect(wd::Resend.all_failed(db, endpoint_id: all["id"], limit: 2)).to eq([2, true])
    expect(wd::Resend.all_failed(db, endpoint_id: all["id"], limit: 2)).to eq([1, false])
    expect(wd::Endpoints.deliveries(db, all["id"], status: "pending").first).to all(include(pending_trigger: "RESEND"))
    expect { wd::Endpoints.deliveries(db, all["id"], status: "lost") }.to raise_error(wd::Endpoints::InvalidRequest, /status/)
  end

  it "marks a live merchant's events as live" do
    live = wd::Endpoints.create(db, merchant_id: endpoint["merchant_id"], url: "https://merchant.example/live", livemode: true,
                                    config: test_config)
    event = outbox_event(merchant_id: endpoint["merchant_id"])
    wd::Fanout.call(db, event)
    expect(JSON.parse(delivery(event.event_id, live["id"])[:body])).to include("livemode" => true)
    expect(JSON.parse(delivery(event.event_id, live["id"])[:body])).not_to have_key("test_event")
  end
end
