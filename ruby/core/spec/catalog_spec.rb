# frozen_string_literal: true

RSpec.describe Catalog, :db do
  let(:merchant) { new_merchant }
  let(:size) { { name: "Size", kind: "ONE", choices: [{ name: "Small", price: 0 }, { name: "Large", price: 80 }] } }
  let(:extras) { { name: "Extras", kind: "ANY", choices: [{ name: "Oat milk", price: 60 }, { name: "Extra shot", price: 90 }] } }
  let(:coffee) { save("Flat white", 450, options: [size, extras]) }

  def save(name, price, **) = Catalog.save(db, merchant_id: merchant, name:, price:, **)
  def ids(product, *names) = product[:options].flat_map { it["choices"] }.select { names.include?(it["name"]) }.map { it["id"] }
  def price(*lines) = Catalog::Lines.price(db, Merchants.find!(db, merchant), lines)
  def stock_of(product) = db[Catalog::PRODUCTS].where(id: product[:id]).get(:stock)
  def invalid(message = nil) = raise_error(Catalog::InvalidRequest, message)

  def order_for(product, quantity = 1)
    Jwallet::Shared::Db.transaction(db) do
      Orders.create_within(db, merchant_id: merchant, intent: "CAPTURE", amount: usd(product[:price] * quantity),
                               stock: { product[:id] => quantity })
    end
  end

  def pay(order, wallet_id: new_wallet(balance: 100_00))
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id], wallet_id:)
  end

  describe "the list" do
    it "adds, changes and takes away, within one shop" do
      bun = save("Bun", 350, description: "Warm at eight", category: "Bakes", online: true)
      changed = save(" Cinnamon\u202E  bun ", 375, id: bun[:id])
      expect(changed).to include(id: bun[:id], name: "Cinnamon bun", price: 375, description: "Warm at eight", online: true)
      expect(described_class.online(db, merchant).map { it[:id] }).to eq([bun[:id]])
      expect { described_class.archive(db, merchant_id: new_merchant, id: bun[:id]) }.to raise_error(Catalog::NotFound)
      described_class.archive(db, merchant_id: merchant, id: bun[:id])
      expect(described_class.on_sale(db, merchant)).to eq([])
    end

    it "refuses names and prices that make no sense" do
      [["", 100], ["x" * 61, 100], ["Tea", 0], ["Tea", 1_000_001]].each do |name, price|
        expect { save(name, price) }.to invalid
      end
    end

    it "keeps the ids of choices that stay, so an open cart stays valid" do
      small, large = coffee[:options].first["choices"]
      groups = [{ id: coffee[:options].first["id"], name: "Cup", kind: "ONE",
                  choices: [{ id: large["id"], name: "Big", price: 100 }, { id: small["id"], name: "Small", price: 0 }] }]
      changed = save("Flat white", 450, id: coffee[:id], options: groups)
      expect(changed[:options].first["choices"].map { it["id"] }).to eq([large["id"], small["id"]])
    end

    it "refuses options nobody could choose from" do
      one = { name: "Size", kind: "ONE", choices: [{ name: "Small", price: 0 }] }
      [[one], [size, size], [size.merge(kind: "SOME")], [size.merge(name: " ")], [extras.merge(choices: [])],
       [extras.merge(choices: [{ name: "Free money", price: -100 }])], [extras] * 7].each do |options|
        expect { save("Tea", 300, options:) }.to invalid, options.inspect
      end
    end
  end

  describe "prices" do
    it "adds the choices to the price, in the shop's order" do
      picked = ids(coffee, "Extra shot", "Large").reverse
      expect(price({ item_id: coffee[:id], choices: picked, quantity: 2 }))
        .to eq([{ "item_id" => coffee[:id], "name" => "Flat white", "detail" => "Large, Extra shot", "price" => 620,
                  "quantity" => 2 }])
    end

    it "refuses choices that do not fit" do
      both = ids(coffee, "Small", "Large")
      [[], both, [both.first, "nosuch"], [both.first, both.first]].each do |choices|
        expect { price({ item_id: coffee[:id], choices:, quantity: 1 }) }.to raise_error(Catalog::Gone), choices.inspect
      end
      small = ids(coffee, "Small")
      groups = coffee[:options].map do |group|
        choices = group["choices"].map { it.transform_keys(&:to_sym).merge(available: false) }
        { **group.transform_keys(&:to_sym), choices: }
      end
      save("Flat white", 450, id: coffee[:id], options: groups)
      expect { price({ item_id: coffee[:id], choices: small, quantity: 1 }) }.to raise_error(Catalog::Gone)
    end

    it "counts one product over all its lines" do
      described_class.count(db, merchant_id: merchant, id: coffee[:id], count: 2)
      small, large = %w[Small Large].map { ids(coffee, it) }
      lines = [{ item_id: coffee[:id], choices: small, quantity: 1 }, { item_id: coffee[:id], choices: large, quantity: 2 }]
      expect { price(*lines) }.to raise_error(Catalog::SoldOut, "only 2 left of Flat white")
    end
  end

  describe "stock" do
    it "applies what changed, not what was typed, when sales came in between" do
      bun = save("Bun", 350, count: { count: 5 })
      pay(order_for(bun, 2))
      expect(described_class.count(db, merchant_id: merchant, id: bun[:id], count: 17, seen: 5)[:stock]).to eq(15)
      expect(described_class.count(db, merchant_id: merchant, id: bun[:id], count: 0, seen: 17)[:stock]).to eq(0)
      expect(described_class.count(db, merchant_id: merchant, id: bun[:id], count: nil)[:stock]).to be_nil
      expect(described_class.count(db, merchant_id: merchant, id: bun[:id], count: 4, seen: 0)[:stock]).to eq(4)
    end

    it "goes back when an authorized card is released, once" do
      bun = save("Bun", 350, count: { count: 3 })
      order = order_for(bun, 3)
      Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id],
                                       payment_method_id: "pm_card_visa")
      expect(stock_of(bun)).to eq(0)
      2.times { Jwallet::Shared::Db.transaction(db) { Orders.void!(db, order[:id], reason: "spec") } }
      expect(stock_of(bun)).to eq(3)
    end

    it "sells the last one once, however many pay at the same moment" do
      bun = save("Bun", 350, count: { count: 3 })
      cake = save("Cake", 900, count: { count: 50 })
      orders = Array.new(10) do |i|
        Jwallet::Shared::Db.transaction(db) do
          stock = { bun[:id] => 1, cake[:id] => 1 }
          Orders.create_within(db, merchant_id: merchant, intent: "CAPTURE", amount: usd(1_250),
                                   stock: i.even? ? stock : stock.to_a.reverse.to_h)
        end
      end
      wallets = Array.new(10) { new_wallet(balance: 5_000) }
      results = race(10) { |i| pay(orders[i], wallet_id: wallets[i]) }
      expect(results.grep(Hash).size).to eq(3)
      expect(results.grep(Orders::SoldOut).size).to eq(7)
      expect([stock_of(bun), stock_of(cake)]).to eq([0, 47])
    end

    it "leaves products nobody counts alone" do
      pay(order_for(save("Tea", 300), 5))
      expect(db[Catalog::Stock::HELD].where(taken: true, product_id: save("Tea", 300)[:id]).count).to eq(0)
    end
  end

  describe Catalog::Photos do
    let(:webp) { "RIFF\x10\x00\x00\x00WEBPVP8 ".b }

    it "keeps pictures, and only those" do
      id = described_class.add(db, merchant_id: merchant, bytes: webp)
      expect(described_class.find!(db, id)).to eq(type: "image/webp", bytes: webp)
      expect(save("Bun", 350, photo_id: id)[:photo_id]).to eq(id)
      ["<svg onload=alert(1)>", "", webp + ("x" * 400_000)].each do |bytes|
        expect { described_class.add(db, merchant_id: merchant, bytes:) }.to invalid
      end
    end

    it "keeps a store's own photo when it forgets unused ones" do
      kept, dropped = Array.new(2) { described_class.add(db, merchant_id: merchant, bytes: webp) }
      Store.save(db, merchant_id: merchant, photo_id: kept)
      db[described_class::TABLE].where(id: [kept, dropped]).update(created_at: Sequel.lit("now() - INTERVAL '2 days'"))
      described_class.add(db, merchant_id: merchant, bytes: webp)
      expect(described_class.find!(db, kept)[:bytes]).to eq(webp)
      expect { described_class.find!(db, dropped) }.to raise_error(Catalog::NotFound)
    end

    it "gives nobody another shop's photo" do
      foreign = described_class.add(db, merchant_id: new_merchant, bytes: webp)
      expect { save("Bun", 350, photo_id: foreign) }.to invalid
      bun = save("Bun", 350, photo_id: described_class.add(db, merchant_id: merchant, bytes: webp))
      expect(save("Bun", 350, id: bun[:id], photo_id: "")[:photo_id]).to be_nil
    end
  end
end
