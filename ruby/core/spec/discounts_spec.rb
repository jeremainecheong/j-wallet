# frozen_string_literal: true

RSpec.describe Discounts, :db do
  let(:merchant) { new_merchant(fee_bps: 300) }
  let(:owner) { SecureRandom.uuid }
  let(:buyer) { new_wallet(balance: 100_000, owner_id: owner) }

  def code(name = "SPRING20", key: SecureRandom.uuid, shop: merchant, **changes)
    terms = { code: name, kind: "PERCENT", currency: "USD", percent_bps: 2_000, min_spend: 0, **changes }
    described_class.create(db, actor: "spec", key:, merchant_id: shop, terms:)
  end

  def apply(order, name = "SPRING20", buyer_id: nil) = described_class.apply(db, order_id: order, code: name, buyer_id:)
  def order(amount = 1_000, **) = new_order(merchant, amount, **)
  def row(order) = Orders.find!(db, order)
  def uses(discount) = db[Discounts::TABLE].where(id: discount[:id]).get(:uses)
  def refused(reason) = raise_error(described_class::Refused) { expect(it.code).to eq(reason) }

  def pay(order, wallet: buyer, key: SecureRandom.uuid, **)
    Payments.pay_with_wallet(db, actor: "spec", key:, order_id: order, wallet_id: wallet, **)
  end

  def start_card(order, buyer_id: nil, **)
    Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id: order,
                                     payment_method_id: "pm_card_visa", buyer_id:, **)
  end

  def decline(attempt)
    Payments::CardPayments.fail(db, attempt_id: attempt.fetch("attempt_id"), code: "card_declined", message: "No")
  end

  describe "tax" do
    def lines(id) = Orders.lines(db, id).map { it.values_at(:amount, :tax) }

    before { Tax.save_rate(db, merchant_id: merchant, name: "Sales tax", percent_ppm: 88_750) }

    it "goes down with the price, and comes back to the cent when the code is taken off" do
      code(percent_bps: 3_333)
      amount = Jwallet::Shared::Money.new(amount_minor: 1_089, currency: "USD")
      asked = [333, 333, 334].each_with_index.map { |price, i| { name: "Bun #{i}", quantity: 1, amount: price } }
      quoted = Tax.quote(db, merchant: Merchants.find!(db, merchant), lines: asked)
      id = Orders.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, intent: "CAPTURE", amount:,
                             lines: quoted[:lines])["id"]
      before = lines(id)

      priced = apply(id)
      expect(lines(id).sum(&:first)).to eq(priced[:amount])
      expect(lines(id).sum(&:last)).to eq((priced[:amount] * 88_750 / 1_088_750.0).round)
      code("FIVER", kind: "AMOUNT", percent_bps: nil, amount: 500)
      apply(id, "FIVER")
      expect(lines(id).sum(&:first)).to eq(589)
      described_class.remove(db, order_id: id)
      expect(lines(id)).to eq(before)
    end

    it "leaves the tip's line alone, and the till says what tax is left" do
      code(percent_bps: 5_000)
      Till.set_tips(db, merchant_id: merchant, tips: true)
      sale = Till::Sales.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, subtotal: 1_089,
                                    lines: [{ name: "Cake", price: 1_000, quantity: 1 }])
      shown = Till::Sales.find!(db, merchant_id: merchant, id: sale)
      id = Till::Sales.open_order(db, code: shown[:code], tip: 200, total: 1_289)[:id]
      expect(apply(id)).to include(amount: 745, discount_amount: 544)
      expect(lines(id)).to eq([[545, 44], [200, 0]])
      expect(Till::Sales.taxes(Till::Sales.find!(db, merchant_id: merchant, id: sale)).sum { it[:amount] }).to eq(44)
    end
  end

  describe "the price" do
    it "drops to what the code leaves, and everything after follows from it" do
      code
      id = order
      expect(apply(id, " spring20 ")).to include(amount: 800, discount_amount: 200, discount_code: "SPRING20")
      paid = pay(id, expected: 800)
      expect(paid["fee_minor"]).to eq(24)
      expect(balance_of(buyer)).to eq(99_200)

      refund = Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: paid["payment_id"])
      expect(refund["amount_minor"]).to eq(800)
      expect(described_class.results(db, [row(id)[:discount_id]]).values.first).to eq(uses: 1, sales: 800, given: 200)
    end

    it "comes back when the code is taken off, and one code replaces another" do
      code
      code("FIVER", kind: "AMOUNT", percent_bps: nil, amount: 500)
      id = order
      apply(id)
      expect(apply(id, "FIVER")).to include(amount: 500, discount_amount: 500)
      expect(described_class.remove(db, order_id: id)).to include(amount: 1_000, discount_amount: 0, discount_id: nil)
    end

    it "stays off a subscription's payment" do
      code
      db[Orders::TABLE].where(id: id = order).update(subscription_charge_id: SecureRandom.uuid)
      expect { apply(id) }.to refused("discount_unknown")
    end

    it "rounds down, and always leaves enough for a card" do
      code(percent_bps: 1_500)
      code("TENNER", kind: "AMOUNT", percent_bps: nil, amount: 1_000)
      expect(apply(order(333))).to include(discount_amount: 49)
      expect(apply(order(700), "TENNER")).to include(amount: 50, discount_amount: 650)
      expect { apply(order(50), "TENNER") }.to refused("discount_too_small")
    end
  end

  describe "who may use it, and when" do
    it "says why it does not work" do
      code("BIG", min_spend: 2_000)
      code("ONCE", once_per_customer: true)
      late = code("LATE", expires_at: Time.now + 60)
      db[Discounts::TABLE].where(id: late[:id]).update(expires_at: Time.now - 1)
      code("THEIRS", shop: new_merchant)

      expect { apply(order, "NOPE") }.to refused("discount_unknown")
      expect { apply(order, "THEIRS") }.to refused("discount_unknown")
      expect { apply(order, "BIG") }.to refused("discount_min_spend")
      expect { apply(order, "LATE") }.to refused("discount_expired")
      expect { apply(order, "ONCE") }.to refused("discount_sign_in")
    end

    it "works once per customer, and a second order open at the same time is refused when it is paid" do
      code(once_per_customer: true)
      first = order
      second = order
      [first, second].each { apply(it, buyer_id: owner) }
      pay(first)
      expect { pay(second) }.to raise_error(Orders::DiscountGone)
      expect { apply(order, buyer_id: owner) }.to refused("discount_already_used")
      expect { start_card(second) }.to raise_error(Orders::DiscountGone)
      expect(row(second)[:status]).to eq("CREATED")
    end

    it "is never used more often than allowed, however many pay at once" do
      discount = code(max_uses: 2)
      orders = Array.new(5) { order }
      orders.each { apply(it) }
      results = race(5) { pay(orders[it]) }
      expect(results.grep(Orders::DiscountGone).size).to eq(3)
      expect(uses(discount)).to eq(2)
      expect { apply(order) }.to refused("discount_used_up")
    end

    it "gives the use back when the card is declined, not when the order is refunded" do
      discount = code(max_uses: 1)
      id = order
      apply(id)
      attempt = start_card(id, expected: 800)
      expect(attempt["amount_minor"]).to eq(800)
      expect(uses(discount)).to eq(1)
      decline(attempt)
      expect(uses(discount)).to eq(0)

      paid = pay(id)
      Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: paid["payment_id"])
      expect(uses(discount)).to eq(1)
    end

    it "counts a split payment once" do
      discount = code(max_uses: 1)
      id = order
      apply(id)
      plan = { order_id: id, buyer_id: owner, wallet_id: buyer, wallet_amount: 300, stripe_payment_method_id: "pm_card_visa",
               card_amount: 500 }
      FundingPlans.approve(db, actor: "spec", key: SecureRandom.uuid, **plan)
      FundingPlans.approve(db, actor: "spec", key: SecureRandom.uuid, **plan, wallet_amount: 200, card_amount: 600)
      expect(uses(discount)).to eq(1)
      attempt = FundingPlans.execute(db, actor: "spec", key: SecureRandom.uuid, order_id: id).fetch("payment_attempt")
      decline(attempt)
      expect(uses(discount)).to eq(0)
    end

    it "stops working on orders that already have it once the shop stops it" do
      discount = code
      id = order
      apply(id)
      described_class.stop(db, merchant_id: merchant, id: discount[:id])
      expect { pay(id) }.to raise_error(Orders::DiscountGone)
      described_class.remove(db, order_id: id)
      expect(pay(id, expected: 1_000)).to include("order_id" => id)
    end
  end

  it "never charges a price the buyer did not see" do
    code
    id = order
    apply(id)
    described_class.remove(db, order_id: id)
    expect { pay(id, expected: 800) }.to raise_error(Orders::PriceChanged)
    expect { start_card(id, expected: 800) }.to raise_error(Orders::PriceChanged)
    expect(balance_of(buyer)).to eq(100_000)
  end

  it "leaves an order alone once somebody is paying it" do
    code
    id = order
    start_card(id)
    expect { apply(id) }.to raise_error(Orders::NotPayable)
    expect { described_class.remove(db, order_id: id) }.to raise_error(Orders::NotPayable)
  end

  it "keeps a tip whole at the till, and stays when the tip changes" do
    code
    Till.set_tips(db, merchant_id: merchant, tips: true)
    lines = [{ name: "Lunch", price: 1_000, quantity: 1 }]
    id = Till::Sales.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, lines:, subtotal: 1_000)
    sale = Till::Sales.find!(db, merchant_id: merchant, id:)
    opened = Till::Sales.open_order(db, code: sale[:code], tip: 100, total: 1_100)
    expect(apply(opened[:id])).to include(amount: 900, discount_amount: 200)
    expect(Till::Sales.open_order(db, code: sale[:code], tip: 100, total: 1_100)).to include(id: opened[:id])

    changed = Till::Sales.open_order(db, code: sale[:code], tip: 300, total: 1_300)
    expect(changed).to include(amount: 1_100, discount_amount: 200, tip_amount: 300)
    pay(changed[:id])
    expect(Till::Sales.tip(Till::Sales.find!(db, merchant_id: merchant, id:))).to eq(300)
    day = Till::Day.summary(db, merchant_id: merchant, from: Time.now - 3_600, to: Time.now + 60)
    expect(day).to include(taken: 1_100, tips: 300, discounts: 200)
  end

  describe "a shop's codes" do
    it "are made once per key, and may be made again once stopped or run out" do
      key = SecureRandom.uuid
      first = code(key:)
      expect(code(key:)[:id]).to eq(first[:id])
      expect { code }.to raise_error(described_class::InvalidRequest, /already have/)
      described_class.stop(db, merchant_id: merchant, id: first[:id])
      second = code
      db[Discounts::TABLE].where(id: second[:id]).update(expires_at: Time.now - 1)
      third = code
      expect(described_class.list(db, merchant_id: merchant).first[:id]).to eq(third[:id])
      expect { described_class.stop(db, merchant_id: new_merchant, id: third[:id]) }.to raise_error(described_class::NotFound)
    end

    it "refuses terms that make no sense" do
      [{ code: "AB" }, { code: "A B$" }, { percent_bps: 9_001 }, { percent_bps: nil }, { kind: "FREE" }, { max_uses: -1 },
       { min_spend: -1 }, { expires_at: Time.now - 1 }, { currency: "usd" }, { currency: "ZZZ" }].each do |changes|
        name = changes.delete(:code) || "FINE"
        expect { code(name, **changes) }.to raise_error(described_class::InvalidRequest), changes.inspect
      end
    end
  end
end
