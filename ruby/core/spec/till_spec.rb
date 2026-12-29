# frozen_string_literal: true

RSpec.describe Till, :db do
  let(:merchant) { new_merchant }
  let(:latte) { Catalog.save(db, merchant_id: merchant, name: "Oat flat white", price: 525) }
  let(:bun) { Catalog.save(db, merchant_id: merchant, name: "Cardamom bun", price: 350) }

  def ring_up(lines: [{ item_id: latte[:id], quantity: 2 }, { item_id: bun[:id], quantity: 1 }], subtotal: 1_400,
              key: SecureRandom.uuid, **)
    id = Till::Sales.create(db, actor: "spec", key:, merchant_id: merchant, lines:, subtotal:, **)
    reload(id)
  end

  def reload(id) = Till::Sales.find!(db, merchant_id: merchant, id:)
  def status(sale) = Till::Sales.status(reload(sale[:id]))
  def open_order(sale, tip: 0) = Till::Sales.open_order(db, code: sale[:code], tip:, total: sale[:subtotal] + tip)
  def closed(code) = raise_error(Till::SaleClosed) { expect(it.code).to eq(code) }

  def pay(order, wallet_id: new_wallet(balance: 100_00))
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id], wallet_id:)
  end

  def start_card(order)
    Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id],
                                     payment_method_id: "pm_card_visa")
  end

  def decline(attempt)
    Payments::CardPayments.fail(db, attempt_id: attempt.fetch("attempt_id"), code: "card_declined", message: "No")
  end

  def cancel(sale) = Till::Sales.cancel(db, merchant_id: merchant, id: sale[:id])

  describe "ringing up" do
    it "fixes names and prices once per key" do
      key = SecureRandom.uuid
      sale = ring_up(key:)
      expect(sale).to include(subtotal: 1_400, tips: false, order_id: nil, confirmation: match(/\A\d{4}\z/))
      expect(sale[:lines]).to eq([{ "name" => "Oat flat white", "price" => 525, "quantity" => 2, "item_id" => latte[:id] },
                                  { "name" => "Cardamom bun", "price" => 350, "quantity" => 1, "item_id" => bun[:id] }])
      expect(ring_up(key:)[:id]).to eq(sale[:id])
      Catalog.save(db, merchant_id: merchant, id: latte[:id], name: "Oat flat white", price: 600)
      expect(reload(sale[:id])[:lines].first["price"]).to eq(525)
    end

    it "takes an amount typed by hand" do
      expect(ring_up(lines: [{ name: "", price: 900, quantity: 1 }], subtotal: 900)[:lines].first["name"]).to eq("Counter sale")
    end

    it "refuses a price that changed since the till loaded, and an item that is gone" do
      expect { ring_up(subtotal: 1_300) }.to closed("till_price_changed")
      Catalog.archive(db, merchant_id: merchant, id: bun[:id])
      expect { ring_up }.to closed("till_item_gone")
    end

    it "keeps typed amounts and items in the order they were rung up, choices included" do
      choices = [{ name: "Oat milk", price: 60 }, { name: "Extra shot", price: 90 }]
      tea = Catalog.save(db, merchant_id: merchant, name: "Tea", price: 300, options: [{ name: "Extras", kind: "ANY", choices: }])
      oat = tea[:options].first["choices"].first["id"]
      sale = ring_up(lines: [{ name: "Mug", price: 900, quantity: 1 }, { item_id: tea[:id], choices: [oat], quantity: 1 }],
                     subtotal: 1_260)
      expect(sale[:lines].map { it.values_at("name", "detail", "price") }).to eq([["Mug", nil, 900], ["Tea", "Oat milk", 360]])
    end

    it "refuses more than there are, and takes them only when the customer pays" do
      Catalog.count(db, merchant_id: merchant, id: bun[:id], count: 1)
      expect { ring_up(lines: [{ item_id: bun[:id], quantity: 2 }], subtotal: 700) }.to closed("till_sold_out")
      left = -> { Catalog.on_sale(db, merchant).find { it[:id] == bun[:id] }[:stock] }
      described_class.set_tips(db, merchant_id: merchant, tips: true)
      first, second = Array.new(2) { ring_up }
      open_order(first)
      order = open_order(first, tip: 100)
      expect(left.call).to eq(1)
      attempt = start_card(order)
      expect { pay(open_order(second)) }.to raise_error(Orders::SoldOut, "Cardamom bun is sold out")
      decline(attempt)
      expect(left.call).to eq(1)
      pay(open_order(second))
      expect(left.call).to eq(0)
    end

    it "refuses what no till would ring up" do
      foreign = Catalog.save(db, merchant_id: new_merchant, name: "Theirs", price: 1)
      expect { ring_up(lines: [{ item_id: foreign[:id], quantity: 1 }], subtotal: 1) }.to closed("till_item_gone")
      [[], [{ item_id: latte[:id], quantity: 0 }], [{ item_id: latte[:id], quantity: 100 }],
       [{ name: "x", price: 0, quantity: 1 }],
       [{ item_id: "nope", quantity: 1 }], [{ name: "x", price: 900_000, quantity: 2 }]].each do |lines|
        expect { ring_up(lines:) }.to raise_error(described_class::InvalidRequest), lines.inspect
      end
    end
  end

  describe "paying" do
    it "goes from waiting to paid, and only money makes it paid" do
      sale = ring_up
      expect(status(sale)).to eq("WAITING")
      Till::Sales.resolve(db, code: sale[:code].upcase)
      expect(status(sale)).to eq("OPENED")
      order = open_order(sale)
      expect(order).to include(amount: 1_400, merchant_id: merchant, merchant_reference: "2 Oat flat white, Cardamom bun")
      expect(status(sale)).to eq("OPENED")
      pay(order)
      expect(reload(sale[:id])).to include(order_status: "COMPLETED", paid_with: "BALANCE", refunded: 0)
      expect(status(sale)).to eq("PAID")
      expect { open_order(sale) }.to closed("till_sale_paid")
      expect { cancel(sale) }.to closed("till_sale_paid")
    end

    it "adds a tip when the shop takes them" do
      expect { open_order(ring_up, tip: 100) }.to raise_error(described_class::InvalidRequest)
      described_class.set_tips(db, merchant_id: merchant, tips: true)
      sale = ring_up
      [-1, 2_001].each { |tip| expect { open_order(sale, tip:) }.to raise_error(described_class::InvalidRequest) }
      pay(open_order(sale, tip: 210))
      expect(Till::Sales.tip(reload(sale[:id]))).to eq(210)
    end

    it "charges what the customer agreed to and nothing else" do
      sale = ring_up
      expect do
        Till::Sales.open_order(db, code: sale[:code], tip: 0, total: 1_399)
      end.to raise_error(described_class::InvalidRequest)
    end

    it "takes what the customer paid ahead, keeps it when the tip changes, and counts it apart" do
      described_class.set_tips(db, merchant_id: merchant, tips: true)
      wallet_id = new_wallet(balance: 100_00)
      buyer = owner_of(wallet_id)
      deal, = Jwallet::Shared::Db.transaction(db) do
        Prepaid.sell!(db, merchant_id: merchant, kind: "DEAL", paid: usd(1_000), value: 1_100, name: "Deal", owner_id: buyer)
      end
      pay(deal, wallet_id:)
      sale = ring_up
      order_id = open_order(sale)[:id]
      Jwallet::Shared::Db.transaction(db) { Prepaid.use!(db, order_id:, buyer_id: buyer) }
      order = open_order(sale, tip: 100)
      expect(order).to include(amount: 1_500, prepaid_amount: 1_100)
      pay(order, wallet_id:)
      expect(reload(sale[:id])).to include(paid_with: "BALANCE", prepaid: 1_100)
      expect(Till::Day.summary(db, merchant_id: merchant, from: Time.now - 60, to: Time.now + 60))
        .to include(taken: 1_500, from_balance: 400, from_card: 0, from_prepaid: 1_100)
    end

    it "keeps one payable order when the tip changes" do
      described_class.set_tips(db, merchant_id: merchant, tips: true)
      sale = ring_up
      first = open_order(sale)
      expect(open_order(sale)[:id]).to eq(first[:id])
      second = open_order(sale, tip: 100)
      expect { pay(first) }.to raise_error(Orders::NotPayable)
      pay(second)
    end

    it "is paid once, however many phones try at once" do
      described_class.set_tips(db, merchant_id: merchant, tips: true)
      sale = ring_up
      wallets = Array.new(6) { new_wallet(balance: 100_00) }
      results = race(6) do |i|
        pay(open_order(sale, tip: i * 10), wallet_id: wallets[i])
      rescue Jwallet::Shared::Db::RetriesExhausted
        retry
      end
      expect(results.grep(Hash).size).to eq(1)
      paid = Orders.find!(db, results.grep(Hash).first["order_id"])
      expect(wallets.sum { balance_of(it) }).to eq((6 * 100_00) - paid[:amount])
      expect(reload(sale[:id])).to include(order_id: paid[:id], order_status: "COMPLETED")
    end

    it "shows a card being charged, and is payable again once it is declined" do
      sale = ring_up
      order = open_order(sale)
      attempt = start_card(order)
      expect(status(sale)).to eq("PAYING")
      expect { cancel(sale) }.to closed("till_sale_paying")
      expect { open_order(sale) }.to closed("till_sale_paying")
      decline(attempt)
      expect(status(sale)).to eq("WAITING")
      expect(open_order(sale)[:id]).to eq(order[:id])
    end
  end

  describe "stopping" do
    it "cannot be paid once cancelled, even by a phone that already pressed Pay" do
      sale = ring_up
      order = open_order(sale)
      2.times { expect(Till::Sales.status(cancel(sale))).to eq("CANCELLED") }
      expect { pay(order) }.to raise_error(Orders::NotPayable)
      expect { open_order(sale) }.to closed("till_sale_cancelled")
    end

    it "is either paid or cancelled when both happen at once" do
      8.times do
        sale = ring_up
        order = open_order(sale)
        wallet_id = new_wallet(balance: 5_000)
        outcomes = race(2) { |i| i.zero? ? pay(order, wallet_id:) : cancel(sale) }
        expect(outcomes.count { it.is_a?(StandardError) }).to eq(1)
        expect(balance_of(wallet_id)).to eq(status(sale) == "PAID" ? 3_600 : 5_000)
      end
    end

    it "cannot be paid after it runs out, whichever way the payment starts" do
      sale = ring_up
      order = open_order(sale)
      db[Orders::TABLE].where(id: order[:id]).update(pay_before: Time.now - 1)
      db[Till::SALES].where(id: sale[:id]).update(expires_at: Time.now - 1)
      expect(status(sale)).to eq("EXPIRED")
      expect { open_order(sale) }.to closed("till_sale_expired")
      expect { pay(order) }.to raise_error(Orders::NotPayable, /in time/)
      expect { start_card(order) }.to raise_error(Orders::NotPayable, /in time/)
    end
  end

  it "keeps shops apart" do
    sale = ring_up
    other = new_merchant
    expect { Till::Sales.find!(db, merchant_id: other, id: sale[:id]) }.to raise_error(described_class::NotFound)
    expect { Till::Sales.cancel(db, merchant_id: other, id: sale[:id]) }.to raise_error(described_class::NotFound)
    expect(Till::Sales.list(db, merchant_id: other).first).to be_empty
  end

  describe "looking back" do
    let(:morning) { Time.now - 3_600 }
    let(:night) { morning + 86_400 }

    before { described_class.set_tips(db, merchant_id: merchant, tips: true) }

    it "adds up the day from what was paid and refunded" do
      ana = SecureRandom.uuid
      first = ring_up(taken_by: ana)
      pay(open_order(first, tip: 100))
      pay(open_order(ring_up(lines: [{ item_id: bun[:id], quantity: 3 }], subtotal: 1_050)))
      ring_up
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id: reload(first[:id])[:order_id],
                                   amount: usd(350))

      day = Till::Day.summary(db, merchant_id: merchant, from: morning, to: night)
      expect(day).to include(sales: 2, taken: 2_550, tips: 100, refunded: 350, from_balance: 2_550, from_card: 0)
      expect(day[:hours].size).to eq(24)
      expect(day[:hours].sum).to eq(2_550)
      expect(day[:items]).to eq([{ name: "Cardamom bun", quantity: 4, amount: 1_400 },
                                 { name: "Oat flat white", quantity: 2, amount: 1_050 }])
      expect(day[:people]).to eq([{ taken_by: ana, sales: 1, amount: 1_500, tips: 100 },
                                  { taken_by: nil, sales: 1, amount: 1_050, tips: 0 }])
      expect(Till::Day.summary(db, merchant_id: merchant, from: morning - 86_400,
                                   to: morning)).to include(sales: 0, taken: 0, refunded: 0)
      expect do
        Till::Day.summary(db, merchant_id: merchant, from: morning,
                              to: morning + 100_000)
      end.to raise_error(described_class::InvalidRequest)
    end

    it "lists paid sales, newest first, with what was refunded" do
      sales = Array.new(3) { ring_up.tap { |sale| pay(open_order(sale)) } }
      ring_up
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id: reload(sales.last[:id])[:order_id])
      page, more = Till::Sales.list(db, merchant_id: merchant, limit: 2)
      expect([page.map { it[:id] }, more]).to eq([sales.last(2).reverse.map { it[:id] }, true])
      expect(page.map { it[:refunded] }).to eq([1_400, 0])
      rest, more = Till::Sales.list(db, merchant_id: merchant, limit: 2, starting_after: page.last[:id])
      expect([rest.map { it[:id] }, more]).to eq([[sales.first[:id]], false])
    end
  end

  describe "with rewards" do
    let(:regular) { new_wallet(balance: 100_00) }
    let(:buyer_id) { db[Sequel[:wallet][:wallets]].where(id: regular).get(:owner_id) }

    before do
      described_class.set_tips(db, merchant_id: merchant, tips: true)
      terms = { kind: "CASHBACK", currency: "USD", percent_bps: 2_000, min_purchase: 100, expiry_months: 6 }
      Rewards.set_program(db, merchant_id: merchant, actor: "spec", terms:)
    end

    def settle(sale, tip: 0, reward: 0)
      Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: open_order(sale, tip:)[:id],
                                   wallet_id: regular, reward:)
      reload(sale[:id])
    end

    def offer(sale, buyer_id) = Till::Sales.reward(db, code: sale[:code], buyer_id:)

    it "offers what covers the sale but not the tip, before there is an order" do
      3.times { settle(ring_up) }
      bun_only = ring_up(lines: [{ item_id: bun[:id], quantity: 1 }], subtotal: 350)
      expect(offer(bun_only, buyer_id)).to include("credit" => 840, "usable" => 350)
      open_order(bun_only, tip: 100)
      expect(offer(bun_only, buyer_id)).to include("usable" => 350)
      expect(offer(bun_only, nil)).to include("credit" => 0, "usable" => 0)
      expect { Till::Sales.reward(db, code: "nothing") }.to raise_error(described_class::NotFound)
    end

    it "keeps what a reward did on the sale, and out of what was taken" do
      expect(settle(ring_up)[:reward]).to eq(used: 0, earned: 280, stamps: 0)
      second = settle(ring_up, tip: 100, reward: 280)
      expect(second[:reward]).to eq(used: 280, earned: 244, stamps: 0)
      Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id: second[:order_id])

      from = Time.now - 3_600
      day = Till::Day.summary(db, merchant_id: merchant, from:, to: from + 86_400)
      expect(day).to include(sales: 2, taken: 2_620, rewards: 280, tips: 100, refunded: 1_220, from_balance: 2_620, from_card: 0)
      expect([day[:hours].sum, day[:people].sum { it[:amount] }]).to eq([2_620, 2_620])
      expect(day[:items].sum { it[:amount] }).to eq(2_800)
    end
  end
end
