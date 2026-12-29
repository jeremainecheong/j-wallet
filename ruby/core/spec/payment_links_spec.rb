# frozen_string_literal: true

RSpec.describe PaymentLinks, :db do
  let(:merchant) { new_merchant }

  def create(key: SecureRandom.uuid, **)
    attributes = { merchant_id: merchant, title: "Cold brew, six bottles", pricing: "FIXED", currency: "USD", amount: 2_400 }
    id = described_class.create(db, actor: "spec", key:, **attributes, **)
    described_class.find!(db, merchant_id: merchant, id:)
  end

  def tip_jar(**) = create(title: "Tip jar", pricing: "OPEN", amount: nil, **)

  def open_order(link, amount: link[:amount], key: SecureRandom.uuid)
    described_class.open_order(db, actor: "spec", key:, code: link[:code], amount:).fetch("id")
  end

  def pay(order_id)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: 100_00))
  end

  def start_card(order_id)
    Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id:, payment_method_id: "pm_card_visa")
  end

  def decline(attempt)
    Payments::CardPayments.fail(db, attempt_id: attempt.fetch("attempt_id"), code: "card_declined", message: "No")
  end

  def reload(link) = described_class.find!(db, merchant_id: merchant, id: link[:id])

  it "creates a link once per key, with a short code that is easy to type" do
    key = SecureRandom.uuid
    link = create(key:)
    expect(link).to include(title: "Cold brew, six bottles", amount: 2_400, quantity: nil, status: "ACTIVE")
    expect(link[:code]).to match(/\A[2-9a-hj-km-np-z]{10}\z/)
    expect(create(key:)[:id]).to eq(link[:id])
    expect(described_class.find_by_code!(db, link[:code].upcase)[:id]).to eq(link[:id])
  end

  it "refuses prices, quantities and words that make no sense" do
    bad = [{ amount: 49 }, { amount: nil }, { amount: 100_000_000 }, { minimum: 100 }, { quantity: 0 }, { quantity: 1_000_001 },
           { title: "  " }, { title: "x" * 81 }, { description: "x" * 281 }, { return_url: "http://shop.example" },
           { currency: "ZZZ" }, { pricing: "AUCTION" }, { pricing: "OPEN" },
           { pricing: "OPEN", amount: nil, minimum: 500, suggested: 400 }, { pricing: "OPEN", amount: nil, minimum: 2_000_000 }]
    bad.each { |attributes| expect { create(**attributes) }.to raise_error(described_class::InvalidRequest), attributes.inspect }
    expect(create(title: "Salt\u202Eevil\n bread")[:title]).to eq("Salt evil bread")
  end

  it "needs a merchant that can take payments" do
    unverified = new_merchant(verified: false)
    db[Sequel[:onboarding][:merchants]].where(id: unverified).update(mode: "LIVE")
    expect { create(merchant_id: unverified) }.to raise_error(Onboarding::NotEligible)
  end

  it "does not show one merchant another's links" do
    link = create
    expect { described_class.find!(db, merchant_id: new_merchant, id: link[:id]) }.to raise_error(described_class::NotFound)
    expect { described_class.update(db, merchant_id: new_merchant, id: link[:id], active: false) }
      .to raise_error(described_class::NotFound)
    expect { described_class.list(db, merchant_id: new_merchant, starting_after: link[:id]) }
      .to raise_error(described_class::NotFound)
  end

  it "pages through a merchant's links, newest first" do
    ids = Array.new(3) { create[:id] }
    first, more = described_class.list(db, merchant_id: merchant, limit: 2)
    expect(more).to be(true)
    rest, more = described_class.list(db, merchant_id: merchant, limit: 2, starting_after: first.last[:id])
    expect(more).to be(false)
    expect((first + rest).map { it[:id] }).to eq(ids.reverse)
  end

  describe "ordering" do
    it "makes an ordinary order that remembers the link, once per key" do
      link = create(return_url: "https://shop.example/thanks")
      key = SecureRandom.uuid
      order = Orders.find!(db, open_order(link, key:))
      expect(order).to include(merchant_id: merchant, amount: 2_400, status: "CREATED", payment_link_id: link[:id],
                               merchant_reference: "Cold brew, six bottles", return_url: "https://shop.example/thanks")
      expect(open_order(link, key:)).to eq(order[:id])
      expect(Orders.event_object(order)).to include("payment_link" => link[:id])
    end

    it "charges the link's price and nothing else" do
      link = create
      [0, 50, 2_399, 2_401].each do |amount|
        expect { open_order(link, amount:) }.to raise_error(described_class::InvalidRequest, /amount must be 2400/)
      end
    end

    it "lets the buyer choose within the limits when the price is open" do
      link = tip_jar(minimum: 200, suggested: 500)
      expect(Orders.find!(db, open_order(link, amount: 1_234))[:amount]).to eq(1_234)
      [199, 1_000_001].each { |amount| expect { open_order(link, amount:) }.to raise_error(described_class::InvalidRequest) }
    end

    it "stops when the link is closed, even for an order made before" do
      link = create
      order_id = open_order(link)
      described_class.update(db, merchant_id: merchant, id: link[:id], active: false)
      expect { open_order(link) }.to raise_error(Orders::NotPayable, /closed/)
      expect { pay(order_id) }.to raise_error(Orders::NotPayable, /closed/)
      described_class.update(db, merchant_id: merchant, id: link[:id], active: true)
      expect(pay(order_id)).to include("order_id" => order_id)
    end
  end

  describe "a limited quantity" do
    it "never sells more than there are, however many pay at once" do
      link = create(quantity: 3)
      orders = Array.new(8) { open_order(link) }
      wallets = Array.new(8) { new_wallet(balance: 100_00) }
      results = race(8) do |i|
        Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: orders[i], wallet_id: wallets[i])
      rescue Jwallet::Shared::Db::RetriesExhausted
        retry
      end
      expect(results.grep(Orders::SoldOut).size).to eq(5)
      expect(described_class.sales(db, [link[:id]])[link[:id]]).to eq({ count: 3, amount: 7_200 })
      expect(described_class.remaining(reload(link))).to eq(0)
      expect(described_class.availability(db, reload(link))).to eq("SOLD_OUT")
      expect { open_order(link) }.to raise_error(Orders::SoldOut)
      expect(wallets.sum { balance_of(it) }).to eq((8 * 100_00) - 7_200)
    end

    it "keeps a unit while a card payment is under way and returns it if the card is declined" do
      link = create(quantity: 1)
      first = open_order(link)
      second = open_order(link)
      attempt = start_card(first)
      expect { start_card(second) }.to raise_error(Orders::SoldOut)
      decline(attempt)
      decline(attempt) # reported twice, returned once
      expect(reload(link)[:taken]).to eq(0)
      start_card(second)
      expect(reload(link)[:taken]).to eq(1)
    end

    it "never charges a buyer who was told it is sold out, even if one comes back" do
      link = create(quantity: 1)
      first, second = Array.new(2) { open_order(link) }
      attempt = start_card(first)
      wallet_id = new_wallet(balance: 100_00)
      ways = { card: SecureRandom.uuid, wallet: SecureRandom.uuid }.map do |way, key|
        next -> { Payments.pay_with_wallet(db, actor: "spec", key:, order_id: second, wallet_id:) } if way == :wallet

        -> { Payments::CardPayments.start(db, actor: "spec", key:, order_id: second, payment_method_id: "pm_card_visa") }
      end
      ways.each { |pay| expect(&pay).to raise_error(Orders::SoldOut) }
      decline(attempt)

      ways.each { |pay| expect(&pay).to raise_error(Orders::SoldOut) }
      expect(reload(link)[:taken]).to eq(0)
      expect(balance_of(wallet_id)).to eq(100_00)
    end

    it "takes one unit for a balance and card plan, and returns it when the plan fails" do
      link = create(quantity: 1)
      wallet_id = new_wallet(balance: 1_000)
      order_id = open_order(link)
      approve = lambda do |wallet_amount|
        FundingPlans.approve(db, actor: "spec", key: SecureRandom.uuid, order_id:, buyer_id: owner_of(wallet_id), wallet_id:,
                                 wallet_amount:, stripe_payment_method_id: "pm_card_visa", card_amount: 2_400 - wallet_amount)
      end
      2.times { approve.call(1_000) } # changed their mind: still one unit
      expect(reload(link)[:taken]).to eq(1)
      attempt = FundingPlans.execute(db, actor: "spec", key: SecureRandom.uuid, order_id:)["payment_attempt"]
      decline(attempt)
      expect(reload(link)[:taken]).to eq(0)

      approve.call(2_400)
      FundingPlans.execute(db, actor: "spec", key: SecureRandom.uuid, order_id:) # the balance does not cover it
      expect(reload(link)[:taken]).to eq(0)
    end

    it "counts what is already sold when a limit is set later" do
      link = create
      2.times { pay(open_order(link)) }
      start_card(open_order(link))
      update = ->(quantity) { described_class.update(db, merchant_id: merchant, id: link[:id], quantity:) }
      expect { update.call(2) }.to raise_error(described_class::InvalidRequest, /at least 3/)
      expect(described_class.remaining(update.call(4))).to eq(1)
      expect(described_class.remaining(update.call(0))).to be_nil
    end
  end

  it "adds up only paid orders, and lists them" do
    link = tip_jar
    paid = open_order(link, amount: 700)
    unpaid = open_order(link, amount: 900)
    new_order(merchant, 100)
    pay(paid)
    expect(described_class.sales(db, [link[:id]])).to eq({ link[:id] => { count: 1, amount: 700 } })
    rows, = Orders.list(db, merchant_id: merchant, payment_link_id: link[:id])
    expect(rows.map { it[:id] }).to contain_exactly(paid, unpaid)
    expect(Orders.list(db, merchant_id: new_merchant, payment_link_id: link[:id]).first).to be_empty
  end

  it "says when the shop cannot take payments" do
    link = create
    expect(described_class.availability(db, link)).to eq("OPEN")
    db[Merchants::TABLE].where(id: merchant).update(status: "SUSPENDED")
    expect(described_class.availability(db, link)).to eq("PAUSED")
  end
end
