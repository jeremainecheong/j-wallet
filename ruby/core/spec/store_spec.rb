# frozen_string_literal: true

RSpec.describe Store, :db do
  let(:merchant) { new_merchant }
  let(:always) { Store::Calendar::DAYS.to_h { [it, [[0, 1440]]] } }
  let(:bun) { Catalog.save(db, merchant_id: merchant, name: "Bun", price: 350, online: true) }
  let(:slug) { "shop-#{SecureRandom.hex(4)}" }

  before do
    bun
    save(slug:, hours: always, address: "1 Elm St", published: true)
  end

  def save(**) = described_class.save(db, merchant_id: merchant, **)
  def refused(code) = raise_error(Store::Refused) { expect(it.code).to eq(code) }
  def left(product) = db[Catalog::PRODUCTS].where(id: product[:id]).get(:stock)

  def place(quantity: 1, item: bun, subtotal: 350 * quantity, key: SecureRandom.uuid, customer: "Ines", **)
    lines = [{ item_id: item[:id], choices: [], quantity: }]
    code = Store::Pickups.place(db, actor: "spec", key:, slug:, lines:, subtotal:, customer:, follow_url: "http://x/o/", **)
    Store::Pickups.follow(db, code:)
  end

  def pay(order, wallet_id = new_wallet(balance: 100_00))
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:order_id], wallet_id:)
    Store::Pickups.find!(db, merchant_id: merchant, id: order[:id])
  end

  def move(order, stage) = Store::Pickups.move(db, merchant_id: merchant, id: order[:id], stage:)
  def told(order) = db[Sequel[:integration][:outbox]].where(partition_key: order[:order_id]).select_order_map(:event_type)

  describe "settings" do
    let(:other) { new_merchant }

    it "starts closed, at an address made from the shop's name" do
      expect(described_class.find(db, merchant_id: other)).to be_nil
      expect(described_class.save(db, merchant_id: other)).to include(published: false, slug: start_with("spec-shop"))
      expect { described_class.open!(db, slug: described_class.find(db, merchant_id: other)[:slug]) }
        .to raise_error(Store::NotFound)
    end

    it "opens only with something to buy, hours and a place to go" do
      open = ->(**fields) { described_class.save(db, merchant_id: other, published: true, **fields) }
      expect { open.call }.to raise_error(Store::InvalidRequest, /at least one item/)
      Catalog.save(db, merchant_id: other, name: "Tea", price: 300, online: true)
      expect { open.call }.to raise_error(Store::InvalidRequest, /when the store is open/)
      expect { open.call(hours: always) }.to raise_error(Store::InvalidRequest, /where customers pick up/)
      expect(open.call(hours: always, address: "2 Elm St")).to include(published: true)
    end

    it "refuses what does not fit, and an address somebody has" do
      { slug: "a b", prep_minutes: 500, slot_minutes: 7, slot_limit: 0, days_ahead: 30, closed_dates: ["tomorrow"],
        hours: { "mon" => [[600, 500]] }, about: "x" * 601, photo_id: SecureRandom.uuid }.each do |field, value|
        expect { save(field => value) }.to raise_error(Store::InvalidRequest), field.to_s
      end
      expect { save(hours: { "mon" => [[0, 600], [500, 700]] }) }.to raise_error(Store::InvalidRequest)
      expect { described_class.save(db, merchant_id: other, slug:) }.to raise_error(Store::InvalidRequest, /already has/)
    end

    it "changes only what it is given" do
      save(about: "Fresh\u202E at eight")
      expect(save(prep_minutes: 20)).to include(about: "Fresh at eight", prep_minutes: 20, address: "1 Elm St", hours: always)
    end

    it "pauses for a while" do
      described_class.pause(db, merchant_id: merchant, minutes: 30)
      expect { place }.to refused("store_paused")
      described_class.pause(db, merchant_id: merchant, minutes: 0)
      expect(place).to include(number: match(/\A[A-Z]\d\d\z/))
    end
  end

  describe "ordering" do
    it "makes one order to pay per key, and shows it to the shop once paid" do
      key = SecureRandom.uuid
      order = place(quantity: 2, key:, note: "No\u0000 nuts", email: " Ana@Example.com ")
      expect(order).to include(amount: 700, asap: true, note: "No nuts", email: "ana@example.com", stage: "NEW")
      expect(place(quantity: 2, key:, note: "No\u0000 nuts", email: " Ana@Example.com ")[:id]).to eq(order[:id])
      expect(Store::Pickups.state(order)).to eq("UNPAID")
      expect(Store::Pickups.queue(db, merchant_id: merchant)).to be_empty
      expect(pay(order)).to include(refunded: 0)
      expect(Store::Pickups.queue(db, merchant_id: merchant).map { it[:id] }).to eq([order[:id]])
      expect(Orders.find!(db, order[:order_id])).to include(return_url: "http://x/o/#{order[:code]}",
                                                            merchant_reference: "2 Bun")
    end

    it "charges the shop's prices and taxes, not the page's" do
      Tax.save_rate(db, merchant_id: merchant, name: "Sales tax", percent_ppm: 100_000)
      expect { place }.to refused("store_price_changed")
      order = place(subtotal: 385)
      expect(db[Orders::LINES].where(order_id: order[:order_id]).first).to include(amount: 385, tax: 35, product_id: bun[:id])
    end

    it "sells only what is online, and never more than there is" do
      Catalog.save(db, merchant_id: merchant, id: bun[:id], name: "Bun", price: 350, count: { count: 1 })
      expect { place(quantity: 2) }.to refused("store_sold_out")
      first = place
      second = place
      pay(first)
      expect(left(bun)).to eq(0)
      expect { pay(second) }.to raise_error(Orders::SoldOut)
      Catalog.save(db, merchant_id: merchant, id: bun[:id], name: "Bun", price: 350, online: false)
      expect { place }.to refused("store_item_gone")
    end

    it "gives the last place at a time to one order" do
      save(slot_limit: 1, prep_minutes: 0, slot_minutes: 60, days_ahead: 1)
      time = Store::Calendar.new(described_class.open!(db, slug:)).days.last.slots.last
      done = race(4) { place(pickup_at: time) }
      expect(done.count { it.is_a?(Hash) }).to eq(1)
      expect { place(pickup_at: time) }.to refused("store_time_gone")
      expect { place(pickup_at: time + 60) }.to refused("store_time_gone")
      expect { place(customer: " ") }.to raise_error(Store::InvalidRequest, /name/)
    end

    it "is closed outside its hours" do
      save(closed_dates: (-1..1).map { (Date.today + it).iso8601 })
      expect { place }.to refused("store_closed")
    end
  end

  describe "the queue" do
    let(:order) { pay(place) }

    it "moves along, back after a slip, and tells the customer once ready" do
      expect(move(order, "PREPARING")).to include(stage: "PREPARING", started_at: be_a(Time))
      expect(move(order, "READY")).to include(ready_at: be_a(Time))
      move(order, "READY")
      expect(told(order).count("store_order.ready")).to eq(1)
      expect(move(order, "COLLECTED")).to include(closed_at: be_a(Time))
      expect(Store::Pickups.queue(db, merchant_id: merchant)).to be_empty
      expect(Store::Pickups.closed(db, merchant_id: merchant)).to match([[include(id: order[:id])], false])
      expect(move(order, "READY")).to include(closed_at: nil)
      expect { Store::Pickups.move(db, merchant_id: new_merchant, id: order[:id], stage: "READY") }
        .to raise_error(Store::NotFound)
    end

    it "lets a customer cancel until the shop starts" do
      expect { Store::Pickups.cancellable!(order, by: "CUSTOMER") }.not_to raise_error
      started = move(order, "PREPARING")
      expect { Store::Pickups.cancellable!(started, by: "CUSTOMER") }.to refused("store_order_started")
      expect { Store::Pickups.cancellable!(started, by: "SHOP") }.not_to raise_error
      expect { Store::Pickups.cancellable!(move(order, "COLLECTED"), by: "SHOP") }.to refused("store_order_collected")
      expect { Store::Pickups.cancellable!(place, by: "CUSTOMER") }.to refused("store_order_unpaid")
    end
  end
end
