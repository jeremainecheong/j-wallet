# frozen_string_literal: true

require_relative "support"

RSpec.describe Mutations::PlaceStoreOrder do
  include BuyerGraphqlHelpers

  def v1 = Jwallet::Core::V1
  def stamp(seconds) = Google::Protobuf::Timestamp.new(seconds:)

  let(:front) do
    small = v1::TillChoice.new(id: "c1", name: "Small")
    size = v1::TillOption.new(id: "o1", name: "Size", kind: :KIND_ONE, choices: [small])
    v1::StoreFront.new(
      store: v1::Store.new(slug: "fern", merchant_name: "Fern & Field", time_zone: "UTC", hours: v1::StoreHours.new),
      address: "1 Pier Rd",
      items: [v1::TillItem.new(id: "i1", name: "Latte", price: usd(450), options: [size], stock: 0),
              v1::TillItem.new(id: "i2", name: "Beans", price: usd(1_200), tax_rate_id: "none")],
      closes_at: stamp(1_796_000_000), days: [v1::PickupDay.new(date: "2026-12-01", times: [stamp(1_796_000_000)])],
      tax: v1::TaxSettings.new(rates: [v1::TaxRate.new(id: "r1", name: "Sales tax", percent_ppm: 88_750)], default_rate_id: "r1")
    )
  end
  let(:placed) do
    v1::StoreOrder.new(code: "k7m2xq9rtb", number: "K47", state: :STORE_ORDER_STATE_UNPAID, merchant_name: "Fern & Field",
                       total: usd(900), refunded: usd(0), order_id: BuyerGraphqlHelpers::ORDER_ID,
                       created_at: stamp(1_796_000_000), ready_by: stamp(1_796_000_600),
                       taxes: [v1::TaxAmount.new(name: "Sales tax", percent_ppm: 88_750, amount_minor: 73)])
  end

  def errors_of(field, result) = result.dig("data", field, "errors")

  def place(**variables)
    query = <<~GRAPHQL
      mutation($slug: String!, $lines: [StoreOrderLineInput!]!, $pickupAt: ISO8601DateTime) {
        placeStoreOrder(input: { slug: $slug, lines: $lines, totalMinor: "900", customer: "Mina", pickupAt: $pickupAt,
                                 idempotencyKey: "k1" }) {
          storeOrder { code number state orderId readyBy total { amountMinor } taxes { name amount { amountMinor } } }
          errors { code message }
        }
      }
    GRAPHQL
    lines = [{ itemId: "i1", choices: ["c1"], quantity: 2 }]
    run_graphql(query, variables: { slug: "Fern", lines:, **variables }.deep_stringify_keys, buyer_id: nil)
  end

  it "shows what is for sale, with the tax each item is sold under" do
    allow(store_stub).to receive(:resolve_store).and_return(front)
    query = '{ store(slug: "fern") { merchantName address closesAt opensAt days { date times } items { name stock ' \
            "taxRate { name } options { name one choices { id priceMinor soldOut } } } } }"
    expect(run_graphql(query, buyer_id: nil).dig("data", "store")).to eq(
      "merchantName" => "Fern & Field", "address" => "1 Pier Rd", "closesAt" => Time.at(1_796_000_000).iso8601, "opensAt" => nil,
      "days" => [{ "date" => "2026-12-01", "times" => [Time.at(1_796_000_000).iso8601] }],
      "items" => [{ "name" => "Latte", "stock" => 0, "taxRate" => { "name" => "Sales tax" },
                    "options" => [{ "name" => "Size", "one" => true,
                                    "choices" => [{ "id" => "c1", "priceMinor" => "0", "soldOut" => false }] }] },
                  { "name" => "Beans", "stock" => nil, "taxRate" => nil, "options" => [] }]
    )
  end

  it "answers null where there is nothing" do
    allow(store_stub).to receive(:resolve_store).and_raise(GRPC::NotFound.new("x"))
    allow(store_stub).to receive(:resolve_store_order).and_raise(GRPC::NotFound.new("x"))
    query = '{ store(slug: "x") { slug } storeOrder(code: "x") { code } }'
    expect(run_graphql(query, buyer_id: nil)["data"]).to eq("store" => nil, "storeOrder" => nil)
  end

  it "places an order for a guest" do
    allow(store_stub).to receive(:place_store_order).and_return(placed)
    result = place(pickupAt: "2026-12-01T10:00:00Z")
    expect(result.dig("data", "placeStoreOrder")).to match(
      "storeOrder" => include("code" => "k7m2xq9rtb", "number" => "K47", "state" => "UNPAID",
                              "taxes" => [{ "name" => "Sales tax", "amount" => { "amountMinor" => "73" } }]), "errors" => []
    )
    expect(store_stub).to have_received(:place_store_order) do |request, **|
      expect(request).to have_attributes(slug: "Fern", subtotal_minor: 900, customer: "Mina", buyer_id: "",
                                         follow_url: "http://localhost:3000/o/", pickup_at: stamp(1_796_119_200))
      expect(request.idempotency).to have_attributes(actor: "store:fern", key: "k1")
      expect(request.lines.map(&:to_h)).to eq([{ item_id: "i1", choices: ["c1"], quantity: 2 }])
    end
  end

  it "says in plain words why an order cannot be placed" do
    { refused("store_price_changed", "x") => ["PRICE_CHANGED", /price has changed/],
      refused("store_time_gone", "x") => ["TIME_GONE", /just taken/],
      refused("store_paused", "x") => ["NOT_PAYABLE", /busy/],
      refused("store_sold_out", "only 1 Latte left") => ["SOLD_OUT", "Only 1 Latte left."],
      refused("merchant_suspended", "x") => ["NOT_PAYABLE", /not taking orders/],
      GRPC::InvalidArgument.new("customer is missing") => ["INVALID", "Customer is missing."],
      GRPC::Unavailable.new("x") => ["RETRY", /not order twice/] }.each do |error, (code, message)|
      allow(store_stub).to receive(:place_store_order).and_raise(error)
      expect(errors_of("placeStoreOrder", place)).to match([{ "code" => code, "message" => message }])
    end
    expect(errors_of("placeStoreOrder", place(lines: []))).to match([include("code" => "INVALID")])
  end

  it "cancels for the customer and starts the card refund" do
    refund = v1::Refund.new(payment_type: "CARD", status: :REFUND_STATUS_PENDING)
    allow(store_stub).to receive_messages(cancel_store_order: v1::CancelStoreOrderResponse.new(refunds: [refund]),
                                          resolve_store_order: placed)
    allow(RefundWorkflows).to receive(:start)
    query = 'mutation { cancelStoreOrder(input: { code: "k7m2xq9rtb", idempotencyKey: "k" }) ' \
            "{ storeOrder { code } errors { code message } } }"
    expect(run_graphql(query, buyer_id: nil).dig("data", "cancelStoreOrder"))
      .to eq("storeOrder" => { "code" => "k7m2xq9rtb" }, "errors" => [])
    expect(RefundWorkflows).to have_received(:start).with(refund)
    allow(store_stub).to receive(:cancel_store_order).and_raise(refused("store_order_started", "x"))
    expect(errors_of("cancelStoreOrder", run_graphql(query, buyer_id: nil))).to match([include("message" => /already started/)])
  end
end
