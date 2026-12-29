# frozen_string_literal: true

RSpec.describe Till::Closings, :db do
  let(:merchant) { new_merchant }
  let(:harbour) { Locations.save(db, merchant_id: merchant, name: "Harbour")[:id] }
  let(:till) { register("Till 1") }

  def register(name) = Till::Registers.save(db, merchant_id: merchant, name:, location_id: harbour)[:id]
  def closing(id = SecureRandom.uuid, on: till) = described_class.create(db, id:, merchant_id: merchant, at: { register_id: on })
  def so_far(on: till) = described_class.so_far(db, merchant_id: merchant, register_id: on)
  def list(**) = described_class.list(db, merchant_id: merchant, **).first.map { it[:number] }

  def ring_up(on: till)
    id = Till::Sales.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, subtotal: 1_000,
                                lines: [{ name: "Tea", price: 1_000, quantity: 1 }], at: { register_id: on })
    Till::Sales.open_order(db, code: Till::Sales.find!(db, merchant_id: merchant, id:)[:code], tip: 100, total: 1_100)[:id]
  end

  def pay(order_id)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: 100_00))
    order_id
  end

  def refund(order_id, amount)
    Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, reason: "x",
                                 amount: Jwallet::Shared::Money.new(amount_minor: amount, currency: "USD"))
  end

  before { Till.set_tips(db, merchant_id: merchant, tips: true) }

  it "fixes what the till took, and starts again from nothing" do
    pay(ring_up)
    expect(so_far).to include(sales: 1, taken: 1_100, tips: 100, from_balance: 1_100, from_card: 0, location_name: "Harbour")
    first = closing
    expect(first).to include(number: 1, sales: 1, taken: 1_100, refunds: 0, register_name: "Till 1", location_name: "Harbour",
                             people: [include(sales: 1, amount: 1_100, tips: 100)])
    expect(so_far).to include(sales: 0, taken: 0, opened_at: first[:closed_at])
    2.times { pay(ring_up) }
    expect(closing).to include(number: 2, sales: 2, taken: 2_200, opened_at: first[:closed_at])
    expect(described_class.find!(db, merchant_id: merchant, id: first[:id])).to include(sales: 1, taken: 1_100)
  end

  it "adds up tax and discount codes as the receipts do" do
    rate = Tax.save_rate(db, merchant_id: merchant, name: "Sales tax", percent_ppm: 88_750)[:id]
    Tax.update(db, merchant_id: merchant, default_rate_id: rate, inclusive: true, number: "")
    Discounts.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant,
                         terms: { code: "HALF", kind: "PERCENT", currency: "USD", percent_bps: 5_000, min_spend: 0 })
    pay(ring_up)
    pay(ring_up.tap { Discounts.apply(db, order_id: it, code: "HALF") })
    receipts = Till::Sales.list(db, merchant_id: merchant).first.sum { |sale| Till::Sales.taxes(sale).sum { it[:amount] } }
    expect(closing).to include(taken: 1_700, discounts: 500, tips: 200,
                               taxes: [{ name: "Sales tax", percent_ppm: 88_750, amount: receipts }])
  end

  it "puts a sale in the closing after it was paid" do
    late = ring_up
    pay(ring_up)
    expect(closing[:sales]).to eq(1)
    pay(late)
    expect(closing).to include(number: 2, sales: 1)
  end

  it "counts a refund once, in the closing after it was given" do
    order = pay(ring_up)
    closing
    refund(order, 300)
    expect(closing).to include(sales: 0, taken: 0, refunds: 1, refunded: 300)
    expect(so_far).to include(refunds: 0, refunded: 0)
  end

  it "closes once for each id, and not without anything to close" do
    expect { closing }.to raise_error(Till::SaleClosed, /Nothing was sold/)
    pay(ring_up)
    id = SecureRandom.uuid
    expect([closing(id), closing(id)].map { it[:number] }).to eq([1, 1])
    expect { closing }.to raise_error(Till::SaleClosed)
    expect { closing("today") }.to raise_error(Till::InvalidRequest)
  end

  it "lets one of two people close at the same moment" do
    3.times { pay(ring_up) }
    answers = Array.new(2) { Thread.new { closing.fetch(:sales) rescue :refused } }.map(&:value) # rubocop:disable Style/RescueModifier
    expect(answers).to contain_exactly(3, :refused)
    expect(list).to eq([1])
  end

  it "keeps tills apart" do
    other = register("Till 2")
    pay(ring_up)
    pay(ring_up(on: other))
    closing
    expect(so_far(on: other)[:sales]).to eq(1)
    closing(on: other)
    expect([list, list(register_id: other), list(location_id: harbour, limit: 1), list(location_id: SecureRandom.uuid)])
      .to eq([[1, 1], [1], [1], []])
    day = ->(**place) { Till::Day.summary(db, merchant_id: merchant, from: Time.now - 60, to: Time.now + 60, **place)[:sales] }
    expect([day.call, day.call(register_id: other), day.call(location_id: harbour)]).to eq([2, 1, 2])
  end

  it "keeps shops apart" do
    pay(ring_up)
    id = closing[:id]
    expect { described_class.find!(db, merchant_id: new_merchant, id:) }.to raise_error(Till::NotFound)
  end

  it "works for a shop without tills" do
    pay(ring_up(on: nil))
    expect(closing(on: nil)).to include(number: 1, sales: 1, register_id: nil, register_name: nil)
  end
end
