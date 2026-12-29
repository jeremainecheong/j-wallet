# frozen_string_literal: true

RSpec.describe "The till", type: :request do
  let(:till) { instance_double(PB::TillService::Stub) }
  let(:sale_id) { "0c9d1f52-6b1e-4c53-9a75-3e4f0c7a2b18" }
  let(:order_id) { "22222222-2222-4222-8222-222222222222" }

  def usd(minor) = PB::Money.new(amount_minor: minor, currency: "USD")
  def at(seconds) = Google::Protobuf::Timestamp.new(seconds:)

  def sale(**)
    PB::TillSale.new(id: sale_id, code: "k7m2xq9rtb", merchant_id:,
                     lines: [PB::TillLine.new(name: "Bun", detail: "Warm", price: usd(350), quantity: 2)],
                     subtotal: usd(700), total: usd(700), status: :TILL_SALE_STATUS_WAITING, confirmation: "0427",
                     created_at: at(1_796_000_000), expires_at: at(1_796_000_900), taken_by: "Ana", **)
  end

  before { CoreClient.stub!(till:) }

  it "rings up a sale as the person signed in, and shows its number" do
    sign_in_as(:cashier)
    allow(till).to receive(:create_till_sale).and_return(sale)
    lines = [{ item: "item-1", choices: %w[a1b2c3], quantity: 2 }, { name: "Mug", price: 900, quantity: 1 }]
    headers = session_headers("Idempotency-Key" => "s1", "JWallet-Till" => "r1", "JWallet-Staff" => "stf_1")
    post "/till/sales", params: { lines:, amount: 1_600 }, headers:, as: :json

    expect(json).to eq(
      "id" => sale_id, "object" => "till_sale", "url" => "http://localhost:3000/t/k7m2xq9rtb", "status" => "waiting",
      "lines" => [{ "name" => "Bun", "detail" => "Warm", "price" => 350, "quantity" => 2 }],
      "subtotal" => 700, "tip" => nil, "total" => 700, "prepaid" => 0,
      "currency" => "usd", "confirmation" => "0427", "order" => nil, "created" => 1_796_000_000, "expires" => 1_796_000_900,
      "paid" => nil, "paid_with" => nil, "refunded" => 0, "taken_by" => "Ana", "register" => nil,
      "location" => nil, "discount" => 0, "reward" => nil, "taxes" => [], "tax_added" => false
    )
    expect(till).to have_received(:create_till_sale) do |request, **|
      expect(request.idempotency.key).to eq("s1")
      expect(request).to have_attributes(merchant_id:, user_id: start_with("4444"), subtotal_minor: 1_600,
                                         place: PB::TillPlace.new(register_id: "r1", staff_token: "stf_1"))
      expect(request.lines.map(&:to_h)).to eq([{ item_id: "item-1", choices: ["a1b2c3"], quantity: 2 },
                                               { name: "Mug", price_minor: 900, quantity: 1 }])
    end
    expect(accounts_stub).not_to have_received(:record_audit_event)
  end

  it "shows which till this is and who is at it" do
    sign_in_as(:cashier)
    wren = PB::TillPerson.new(id: "p1", name: "Wren")
    front = PB::TillRegister.new(id: "r1", name: "Front", location_id: "l1", location_name: "Harbour")
    allow(till).to receive(:get_till)
      .and_return(PB::Till.new(currency: "USD", registers: [front], register_id: "r1", staff: [wren], person: wren))
    get "/till", headers: session_headers("JWallet-Till" => "r1", "JWallet-Staff" => "stf_1")
    expect(json).to include("register" => "r1", "staff" => [{ "id" => "p1", "name" => "Wren", "working_since" => nil }],
                            "person" => include("id" => "p1"), "clock" => false,
                            "registers" => [{ "id" => "r1", "object" => "till_register", "name" => "Front", "location" => "l1",
                                              "location_name" => "Harbour" }])
    place = PB::TillPlace.new(register_id: "r1", staff_token: "stf_1")
    expect(till).to have_received(:get_till).with(PB::GetTillRequest.new(merchant_id:, place:), anything)
  end

  it "starts and ends work" do
    sign_in_as(:cashier)
    allow(till).to receive(:clock_till).and_return(PB::ClockTillResponse.new(started_at: at(100), ended_at: at(200)))
    post "/till/clock", params: { working: false }, headers: session_headers("JWallet-Staff" => "stf_1")
    expect(json).to eq("object" => "till_clock", "started" => 100, "ended" => 200)
    place = PB::TillPlace.new(staff_token: "stf_1")
    expect(till).to have_received(:clock_till).with(PB::ClockTillRequest.new(merchant_id:, place:, working: false), anything)
  end

  it "lets someone type their PIN, and leave" do
    sign_in_as(:cashier)
    person = PB::TillPerson.new(id: "p1", name: "Wren")
    allow(till).to receive_messages(sign_in_till: PB::SignInTillResponse.new(person:, token: "stf_1"),
                                    sign_out_till: PB::SignOutTillResponse.new)
    post "/till/person", params: { id: "p1", pin: "4821" }, headers: session_headers("JWallet-Till" => "r1")
    expect(json).to eq("object" => "till_sign_in", "token" => "stf_1",
                       "person" => { "id" => "p1", "name" => "Wren", "working_since" => nil })
    expect(till).to have_received(:sign_in_till)
      .with(PB::SignInTillRequest.new(merchant_id:, register_id: "r1", person_id: "p1", pin: "4821"), anything)
    delete "/till/person", headers: session_headers("JWallet-Staff" => "stf_1")
    expect(till).to have_received(:sign_out_till).with(PB::SignOutTillRequest.new(merchant_id:, staff_token: "stf_1"), anything)
    allow(till).to receive(:sign_in_till).and_raise(grpc_error(GRPC::FailedPrecondition, "4 tries left", "staff_pin_wrong"))
    post "/till/person", params: { id: "p1", pin: "0000" }, headers: session_headers
    expect([response.status, json.dig("error", "code")]).to eq([409, "staff_pin_wrong"])
    expect(accounts_stub).not_to have_received(:record_audit_event)
  end

  it "refuses lines that are not lines" do
    sign_in_as(:cashier)
    [nil, "x", [1], [{ price: "nine", quantity: 1 }], [{ price: 1, quantity: 2**40 }],
     [{ item: "x", choices: "all", quantity: 1 }], [{ price: 1, quantity: 1 }] * 61].each do |lines|
      post "/till/sales", params: { lines:, amount: 1 }, headers: session_headers, as: :json
      expect(json.dig("error", "param")).to eq("lines"), lines.inspect
    end
  end

  it "passes on why a sale cannot be rung up" do
    sign_in_as(:cashier)
    allow(till).to receive(:create_till_sale)
      .and_raise(grpc_error(GRPC::FailedPrecondition, "a price has changed", "till_price_changed"))
    post "/till/sales", params: { lines: [{ item: "i", quantity: 1 }], amount: 1 }, headers: session_headers, as: :json
    expect([response.status, json.dig("error", "code")]).to eq([409, "till_price_changed"])
  end

  it "says when a sale is paid, and how" do
    sign_in_as(:viewer)
    paid = sale(status: :TILL_SALE_STATUS_PAID, order_id:, tip: usd(100), total: usd(800), paid_at: at(1_796_000_030),
                paid_with: "BALANCE", refunded: usd(200), reward_used: usd(300), reward_earned: usd(0), stamps_earned: 1)
    allow(till).to receive_messages(get_till_sale: paid,
                                    list_till_sales: PB::ListTillSalesResponse.new(
                                      sales: [paid], has_more: true
                                    ))
    get "/till/sales/#{sale_id}", headers: session_headers
    expect(json).to include("status" => "paid", "order" => order_id, "tip" => 100, "total" => 800, "paid" => 1_796_000_030,
                            "paid_with" => "balance", "refunded" => 200,
                            "reward" => { "used" => 300, "earned" => 0, "stamps" => 1 })
    get "/till/sales?limit=1", headers: session_headers
    expect(json).to include("has_more" => true, "data" => [include("id" => sale_id)])
  end

  it "keeps each job to those allowed to do it" do
    allow(till).to receive_messages(get_till: PB::Till.new(merchant_name: "Kinfolk", currency: "USD"), cancel_till_sale: sale)
    allowed = lambda do |role|
      sign_in_as(role)
      Rails.cache.clear
      get "/till", headers: session_headers
      open = response.status
      post "/till/sales/#{sale_id}/cancel", headers: session_headers
      sell = response.status
      statuses = ["/till/items", "/till/items/x", "/till/items/x/archive", "/till/settings"].map do |path|
        post path, headers: session_headers
        response.status
      end
      get "/till/day", headers: session_headers
      [open, sell, statuses.uniq, response.status]
    end
    allow(till).to receive(:archive_till_item).and_raise(grpc_error(GRPC::InvalidArgument, "no", "parameter_invalid"))
    expect(allowed[:cashier]).to eq([200, 200, [403], 403])
    expect(allowed[:viewer]).to eq([200, 403, [403], 400])
    expect(allowed[:support]).to eq([200, 200, [400], 400])
  end

  it "needs a person, not a key" do
    get "/till", headers: auth_headers
    expect(response).to have_http_status(:unauthorized)
  end

  it "keeps the shop's items and tips, and notes who changed them" do
    sign_in_as(:support)
    item = PB::TillItem.new(id: sale_id, name: "Bun", price: usd(350))
    allow(till).to receive_messages(save_till_item: item, set_till_tips: PB::Till.new(currency: "USD", tips: true, items: [item]))
    post "/till/items/#{sale_id}", params: { name: "Bun", price: 350 }, headers: session_headers
    expect(json).to eq("id" => sale_id, "object" => "till_item", "name" => "Bun", "price" => 350, "archived" => false,
                       "description" => "", "category" => "", "options" => [], "stock" => nil, "online" => false, "photo" => nil,
                       "tax_rate" => nil)
    expect(till).to have_received(:save_till_item).with(having_attributes(merchant_id:, id: sale_id, price_minor: 350), anything)
    post "/till/settings", params: { tips: true }, headers: session_headers
    expect(json).to include("tips" => true, "items" => [include("name" => "Bun")])
    expect(accounts_stub).to have_received(:record_audit_event).with(having_attributes(action: "till_item.changed"), anything)
  end

  it "takes everything there is to say about an item, and leaves out what was not said" do
    sign_in_as(:support)
    allow(till).to receive(:save_till_item) do |request, **|
      PB::TillItem.new(id: sale_id, name: request.name, price: usd(request.price_minor), options: request.options.options.to_a,
                       stock: request.stock.count, photo_id: request.photo_id)
    end
    options = [{ name: "Size", kind: "one",
                 choices: [{ name: "Small", price: 0 }, { name: "Large", price: 80, sold_out: true }] }]
    post "/till/items", params: { name: "Tea", price: 300, photo: "p1", options:, stock: { count: 0, seen: 4 } },
                        headers: session_headers, as: :json
    expect(json).to include("stock" => 0, "photo" => "p1",
                            "options" => [include("kind" => "one", "choices" => [include("price" => 0),
                                                                                 include("price" => 80, "sold_out" => true)])])
    expect(till).to have_received(:save_till_item) do |request, **|
      expect([request.has_description?, request.has_online?, request.stock.seen]).to eq([false, false, 4])
    end
    [{ options: "x" }, { options: [{ name: "a", kind: "some", choices: [] }] }, { stock: { count: -1 } },
     { options: [{ name: "a", kind: "any", choices: [{ name: "b", price: "1" }] }] }].each do |bad|
      post "/till/items", params: { name: "Tea", price: 300, **bad }, headers: session_headers, as: :json
      expect(response).to have_http_status(:bad_request), bad.inspect
    end
  end

  it "lets whoever sells say how many are left" do
    sign_in_as(:cashier)
    allow(till).to receive(:set_till_item_stock).and_return(PB::TillItem.new(id: sale_id, name: "Bun", price: usd(350), stock: 3))
    post "/till/items/#{sale_id}/stock", params: { count: 3, seen: 5 }, headers: session_headers, as: :json
    expect(json).to include("stock" => 3)
    post "/till/items/#{sale_id}/stock", params: { count: nil }, headers: session_headers, as: :json
    expect(till).to have_received(:set_till_item_stock).with(having_attributes(stock: PB::StockCount.new), anything)
  end

  it "takes a photo and shows it to anyone" do
    sign_in_as(:support)
    allow(till).to receive_messages(add_product_photo: PB::AddProductPhotoResponse.new(photo_id: "p1"),
                                    get_product_photo: PB::GetProductPhotoResponse.new(type: "image/webp", image: "RIFF".b))
    post "/till/photos", params: { image: Base64.strict_encode64("RIFF") }, headers: session_headers, as: :json
    expect(json).to include("id" => "p1")
    expect(till).to have_received(:add_product_photo).with(having_attributes(merchant_id:, image: "RIFF"), anything)
    ["not base64!", nil, "A" * 560_004].each do |image|
      post "/till/photos", params: { image: }, headers: session_headers, as: :json
      expect(json.dig("error", "param")).to eq("image")
    end
    get "/photos/p1"
    expect([response.body, response.media_type, response.headers["Cache-Control"]])
      .to match(["RIFF", "image/webp", include("immutable")])
  end

  it "adds up a day" do
    sign_in_as(:viewer)
    totals = { discounts: 0, taken: 800, tips: 100, rewards: 300, refunded: 0, fees: 20, from_balance: 800, from_card: 0,
               from_prepaid: 0 }
    day = PB::TillDay.new(sales: 1, hours: [0, 800], items: [PB::TillDay::Item.new(name: "Bun", quantity: 2, amount: usd(700))],
                          people: [PB::TillDay::Person.new(sales: 1, amount: usd(800), tips: usd(100))],
                          **totals.transform_values { usd(it) })
    allow(till).to receive(:get_till_day).and_return(day)
    get "/till/day?from=1796000000&to=1796086400", headers: session_headers
    expect(json).to eq("object" => "till_day", "sales" => 1, "currency" => "usd", "taken" => 800, "discounts" => 0, "tips" => 100,
                       "rewards" => 300, "refunded" => 0, "fees" => 20, "from_balance" => 800, "from_card" => 0,
                       "from_prepaid" => 0, "hours" => [0, 800],
                       "items" => [{ "name" => "Bun", "quantity" => 2, "amount" => 700 }],
                       "people" => [{ "name" => nil, "sales" => 1, "amount" => 800, "tips" => 100 }])
    expect(till).to have_received(:get_till_day).with(having_attributes(from: at(1_796_000_000), to: at(1_796_086_400)), anything)
  end

  describe "the end of the day" do
    let(:closing) do
      totals = { taken: 800, discounts: 0, tips: 100, rewards: 0, refunded: 50, fees: 20, from_balance: 800, from_card: 0,
                 from_prepaid: 0 }
               .transform_values { usd(it) }
      PB::TillClosing.new(id: "c1", number: 4, register_name: "Front", location_name: "Harbour", opened_at: at(100),
                          closed_at: at(200), closed_by: "Wren", sales: 3, refunds: 1, **totals,
                          taxes: [PB::TaxAmount.new(name: "VAT", percent_ppm: 200_000, amount_minor: 116)],
                          people: [PB::TillDay::Person.new(name: "Wren", sales: 3, amount: usd(800), tips: usd(100))])
    end

    it "lets a cashier close the till without the amounts" do
      sign_in_as(:cashier)
      allow(till).to receive(:close_till_day).and_return(closing)
      post "/till/closings", params: { id: "c1" }, headers: session_headers("JWallet-Till" => "r1", "JWallet-Staff" => "stf_1")
      expect(json).to eq("id" => "c1", "object" => "till_closing", "number" => 4, "register" => "Front", "location" => "Harbour",
                         "opened" => 100, "closed" => 200, "closed_by" => "Wren", "sales" => 3, "refunds" => 1,
                         "currency" => "usd", "money" => nil)
      expect(till).to have_received(:close_till_day).with(
        having_attributes(id: "c1", user_id: start_with("4444"),
                          place: PB::TillPlace.new(register_id: "r1", staff_token: "stf_1")), anything
      )
      ["/till/closings", "/till/closings/c1"].each do |path|
        get path, headers: session_headers
        expect(response).to have_http_status(:forbidden)
      end
    end

    it "shows the amounts to whoever may see them" do
      sign_in_as(:viewer)
      allow(till).to receive_messages(get_open_till_day: closing, get_till_closing: closing,
                                      list_till_closings: PB::ListTillClosingsResponse.new(closings: [closing], has_more: true))
      get "/till/closings/now", headers: session_headers
      expect(json["money"]).to eq("taken" => 800, "discounts" => 0, "tips" => 100, "rewards" => 0, "refunded" => 50, "fees" => 20,
                                  "from_balance" => 800, "from_card" => 0, "from_prepaid" => 0,
                                  "taxes" => [{ "name" => "VAT", "percent_ppm" => 200_000, "amount" => 116 }],
                                  "people" => [{ "name" => "Wren", "sales" => 3, "amount" => 800, "tips" => 100 }])
      get "/till/closings/c1", headers: session_headers
      expect(json).to include("number" => 4)
      get "/till/closings?register=r1&limit=20&starting_after=c9", headers: session_headers
      expect(json).to include("has_more" => true, "data" => [include("id" => "c1")])
      expect(till).to have_received(:list_till_closings)
        .with(PB::ListTillClosingsRequest.new(merchant_id:, register_id: "r1", limit: 20, starting_after: "c9"), anything)
      post "/till/closings", params: { id: "c1" }, headers: session_headers
      expect(response).to have_http_status(:forbidden)
    end
  end

  it "keeps a shared-demo visitor's words off the till" do
    ENV["JWALLET_SHARED_DEMO"] = "1"
    sign_in_as(:owner)
    allow(till).to receive(:create_till_sale).and_return(sale)
    post "/till/sales", params: { lines: [{ name: "rude", price: 100, quantity: 1 }], amount: 100 }, headers: session_headers,
                        as: :json
    expect(till).to have_received(:create_till_sale) { |request, **| expect(request.lines.first.name).to eq("") }
    post "/till/sales", params: { lines: [], amount: 50_001 }, headers: session_headers, as: :json
    expect(response).to have_http_status(:forbidden)
  ensure
    ENV.delete("JWALLET_SHARED_DEMO")
  end
end
