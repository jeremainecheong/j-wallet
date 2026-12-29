# frozen_string_literal: true

RSpec.describe "The online store, for staff", type: :request do
  let(:core_store) { instance_double(PB::StoreService::Stub) }
  let(:id) { "0c9d1f52-6b1e-4c53-9a75-3e4f0c7a2b18" }
  let(:shop) do
    PB::Store.new(merchant_id:, merchant_name: "Fern & Field", slug: "fern", published: true, prep_minutes: 10, slot_minutes: 15,
                  hours: PB::StoreHours.new(ranges: [PB::OpeningHours.new(day: "mon", opens: 480, closes: 1_020)]),
                  closed: PB::StoreDates.new, days_ahead: 3, time_zone: "America/New_York")
  end

  def usd(minor) = PB::Money.new(amount_minor: minor, currency: "USD")
  def at(seconds) = Google::Protobuf::Timestamp.new(seconds:)

  def order(**)
    PB::StoreOrder.new(id:, code: "k7m2xq9rtb", merchant_id:, number: "K47", customer: "Mina", state: :STORE_ORDER_STATE_NEW,
                       lines: [PB::TillLine.new(name: "Bun", detail: "Warm", price: usd(350), quantity: 2)], total: usd(700),
                       refunded: usd(0), asap: true, ready_by: at(1_796_000_600), created_at: at(1_796_000_000),
                       paid_at: at(1_796_000_030), order_id: "22222222-2222-4222-8222-222222222222", **)
  end

  before { CoreClient.stub!(store: core_store) }

  it "shows a cashier what to make" do
    sign_in_as(:cashier)
    allow(core_store).to receive_messages(get_store: shop, list_store_queue: PB::ListStoreOrdersResponse.new(orders: [order]))
    get "/till/orders", headers: session_headers
    expect(json["store"]).to include("slug" => "fern", "url" => "http://localhost:3000/s/fern", "slot_limit" => nil,
                                     "hours" => [{ "day" => "mon", "opens" => 480, "closes" => 1_020 }])
    expect(json["orders"]).to eq(
      [{ "id" => id, "object" => "store_order", "number" => "K47", "customer" => "Mina", "note" => "", "state" => "new",
         "lines" => [{ "name" => "Bun", "detail" => "Warm", "price" => 350, "quantity" => 2 }], "total" => 700, "discount" => 0,
         "refunded" => 0, "currency" => "usd", "asap" => true, "order" => "22222222-2222-4222-8222-222222222222",
         "cancelled_by" => nil, "url" => "http://localhost:3000/o/k7m2xq9rtb", "ready_by" => 1_796_000_600,
         "created" => 1_796_000_000, "paid" => 1_796_000_030, "started" => nil, "ready" => nil, "closed" => nil }]
    )
  end

  it "asks for no orders of a shop without a store" do
    sign_in_as(:cashier)
    allow(core_store).to receive(:get_store).and_return(PB::Store.new)
    get "/till/orders", headers: session_headers
    expect(json).to include("store" => nil, "orders" => [])
  end

  it "moves an order along, without a line in the team's history" do
    sign_in_as(:cashier)
    allow(core_store).to receive(:move_store_order).and_return(order(state: :STORE_ORDER_STATE_READY))
    post "/till/orders/#{id}/stage", params: { stage: "ready" }, headers: session_headers, as: :json
    expect(json["state"]).to eq("ready")
    expect(core_store).to have_received(:move_store_order)
      .with(have_attributes(merchant_id:, id:, state: :STORE_ORDER_STATE_READY), anything)
    post "/till/orders/#{id}/stage", params: { stage: "cancelled" }, headers: session_headers, as: :json
    expect([response.status, json.dig("error", "param")]).to eq([400, "stage"])
    expect(accounts_stub).not_to have_received(:record_audit_event)
  end

  it "cancels for whoever may refund, and sends card money back" do
    sign_in_as(:cashier)
    post "/till/orders/#{id}/cancel", headers: session_headers, as: :json
    expect(response).to have_http_status(:forbidden)

    sign_in_as(:owner)
    card, wallet = [%w[CARD PENDING], %w[WALLET SUCCEEDED]].map do |type, status|
      PB::Refund.new(id: type, payment_type: type, status: :"REFUND_STATUS_#{status}", amount: usd(700))
    end
    answer = PB::CancelStoreOrderResponse.new(order:, refunds: [card, wallet])
    allow(core_store).to receive(:cancel_store_order).and_return(answer)
    allow(RefundWorkflows).to receive(:start)
    post "/till/orders/#{id}/cancel", headers: session_headers, as: :json
    expect(response).to have_http_status(:ok)
    expect(RefundWorkflows).to have_received(:start).once.with(card)
    expect(accounts_stub).to have_received(:record_audit_event).with(have_attributes(action: "store_order.cancelled"), anything)
  end

  it "changes only what was sent" do
    sign_in_as(:owner)
    allow(core_store).to receive(:save_store).and_return(shop)
    params = { slug: "fern", published: true, slot_limit: nil, hours: [{ day: "mon", opens: 480, closes: 1_020 }] }
    post "/till/store", params:, headers: session_headers, as: :json
    expect(core_store).to have_received(:save_store) do |request, **|
      expect(request.to_h).to eq(merchant_id:, slug: "fern", published: true, slot_limit: 0,
                                 hours: { ranges: [{ day: "mon", opens: 480, closes: 1_020 }] })
    end
  end

  it "refuses hours that are not hours" do
    sign_in_as(:owner)
    [[1], [{ day: "mon", opens: "8am", closes: 9 }], "always"].each do |hours|
      post "/till/store", params: { hours: }, headers: session_headers, as: :json
      expect([response.status, json.dig("error", "param")]).to eq([400, "hours"])
    end
  end

  it "lets a cashier take a break from orders but not change the store" do
    sign_in_as(:cashier)
    allow(core_store).to receive_messages(pause_store: shop, set_store_prep: shop)
    post "/till/store/pause", params: { minutes: 30 }, headers: session_headers, as: :json
    post "/till/store/prep", params: { minutes: 25 }, headers: session_headers, as: :json
    expect(core_store).to have_received(:pause_store).with(have_attributes(minutes: 30), anything)
    expect(core_store).to have_received(:set_store_prep).with(have_attributes(minutes: 25), anything)
    post "/till/store", params: { about: "x" }, headers: session_headers, as: :json
    expect(response).to have_http_status(:forbidden)
  end
end
