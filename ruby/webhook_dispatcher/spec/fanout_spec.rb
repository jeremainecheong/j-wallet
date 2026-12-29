# frozen_string_literal: true

RSpec.describe Jwallet::WebhookDispatcher::Fanout, :db do
  let(:merchant_id) { new_merchant }

  it "returns the secret once on create and never in listings" do
    endpoint = new_endpoint(merchant_id:)
    expect(endpoint["secret"]).to match(/\Awhsec_\h{64}\z/)
    stored = wd::Endpoints.find!(db, endpoint["id"])[:secret]
    expect(stored).to start_with("enc1.")
    expect(wd::Endpoints.reveal(endpoint["id"], stored)).to eq(endpoint["secret"])
    expect(wd::Endpoints.list(db, merchant_id:)).to contain_exactly(hash_excluding("secret"))
  end

  it "validates URLs and event types" do
    expect { wd::Endpoints.create(db, merchant_id:, url: "http://shop.example/") }
      .to raise_error(wd::Endpoints::InvalidRequest, /scheme/)
    expect do
      new_endpoint(merchant_id:, events: ["Payment Succeeded"])
    end.to raise_error(wd::Endpoints::InvalidRequest, /event types/)
    expect { new_endpoint(merchant_id: "nope") }.to raise_error(wd::Endpoints::InvalidRequest, /UUID/)
    expect { wd::Endpoints.create(db, merchant_id: SecureRandom.uuid, url: "https://shop.example/") }
      .to raise_error(wd::Endpoints::NotFound, /merchant/)
  end

  it "creates one delivery per subscribed endpoint of the event's merchant, once" do
    all = new_endpoint(merchant_id:)
    payments = new_endpoint(merchant_id:, events: ["payment.succeeded"])
    new_endpoint(merchant_id:, events: ["order.created"])
    new_endpoint # another merchant
    event = outbox_event(merchant_id:)

    expect(wd::Fanout.call(db, event)).to eq(2)
    expect(wd::Fanout.call(db, event)).to eq(0) # Kafka redelivery
    expect(db[wd::Tables::DELIVERIES].where(event_id: event.event_id).select_map(:endpoint_id))
      .to contain_exactly(all["id"], payments["id"])
    body = JSON.parse(delivery(event.event_id, all["id"])[:body])
    expect(body).to include("id" => event.event_id, "type" => "payment.succeeded")
  end

  it "fans out a batch of several merchants' events, each to its own endpoints" do
    mine = new_endpoint(merchant_id:, events: ["payment.succeeded"])
    other = new_endpoint
    events = [outbox_event(merchant_id:), outbox_event(merchant_id:, type: "order.created"),
              outbox_event(merchant_id: other["merchant_id"])]

    expect(wd::Fanout.call_all(db, events + [events.first])).to contain_exactly(events[0].event_id, events[2].event_id)
    expect(db[wd::Tables::DELIVERIES].select_map(%i[event_id endpoint_id]))
      .to contain_exactly([events[0].event_id, mine["id"]], [events[2].event_id, other["id"]])
    expect(wd::Fanout.call_all(db, events)).to be_empty
  end

  it "skips events with no merchant and disabled endpoints" do
    endpoint = new_endpoint(merchant_id:)
    wd::Endpoints.disable(db, endpoint["id"])
    expect(wd::Fanout.call(db, outbox_event(merchant_id:))).to eq(0)
    no_merchant = outbox_event(merchant_id:).with(payload: { "wallet_id" => SecureRandom.uuid })
    expect(wd::Fanout.call(db, no_merchant)).to eq(0)
  end

  it "cancels pending deliveries when an endpoint is disabled" do
    endpoint = new_endpoint(merchant_id:)
    event = outbox_event(merchant_id:)
    wd::Fanout.call(db, event)
    wd::Endpoints.disable(db, endpoint["id"])
    expect(delivery(event.event_id, endpoint["id"])).to include(status: "CANCELLED")
  end
end
