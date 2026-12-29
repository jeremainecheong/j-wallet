# frozen_string_literal: true

RSpec.describe Till::People, :db do
  let(:merchant) { new_merchant }
  let(:harbour) { Locations.save(db, merchant_id: merchant, name: "Harbour")[:id] }
  let(:now) { Time.now }
  let(:wren) { hire("Wren") }
  let(:iris) { hire("Iris") }

  def hire(name) = Staff.save(db, merchant_id: merchant, name:, pin: "4821")[:id]
  def rule(share_tips:) = Staff::Shifts.set_settings(db, merchant_id: merchant, clock: true, share_tips:)
  def clock_in(id, location_id = harbour) = Staff::Shifts.clock_in(db, merchant_id: merchant, staff_id: id, location_id:)

  def sell(by, tip: 0, code: nil)
    register = Till::Registers.list(db, merchant_id: merchant).first ||
               Till::Registers.save(db, merchant_id: merchant, name: "Till 1", location_id: harbour)
    _, token = Staff.sign_in(db, merchant_id: merchant, id: by, pin: "4821")
    id = Till::Sales.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, subtotal: 1_000,
                                lines: [{ name: "Tea", price: 1_000, quantity: 1 }],
                                at: { register_id: register[:id], staff_token: token })
    sale = Till::Sales.find!(db, merchant_id: merchant, id:)
    order = Till::Sales.open_order(db, code: sale[:code], tip:, total: 1_000 + tip)
    Discounts.apply(db, order_id: order[:id], code:) if code
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: order[:id],
                                 wallet_id: new_wallet(balance: 100_00))
    order[:id]
  end

  def people(**)
    described_class.summary(db, merchant_id: merchant, from: now - 3600, to: now + 3600, **).to_h { [it[:staff_id], it] }
  end

  def refund(order_id, amount)
    Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, reason: "x",
                                 amount: Jwallet::Shared::Money.new(amount_minor: amount, currency: "USD"))
  end

  before { Till.set_tips(db, merchant_id: merchant, tips: true) }

  it "adds up what each person sold and worked" do
    rule(share_tips: false)
    clock_in(iris)
    2.times { sell(wren, tip: 150) }
    expect(people[wren]).to include(sales: 2, amount: 2_300, tips: 300, tips_due: 300, refunded: 0, seconds: 0, working: false)
    expect(people[iris]).to include(sales: 0, amount: 0, tips_due: 0, working: true, seconds: be_between(0, 60))
    expect(people(location_id: SecureRandom.uuid)).to be_empty
  end

  it "shares a tip between everyone there when it was paid, to the cent" do
    rule(share_tips: true)
    max = hire("Max")
    [wren, iris].each { clock_in(it) }
    sell(wren, tip: 101)
    clock_in(max)
    sell(wren, tip: 100)
    due = people.transform_values { it[:tips_due] }
    expect(due.values.sum).to eq(201)
    expect(due[max]).to be_between(33, 34)
    expect(due.values_at(wren, iris)).to all(be_between(83, 85))
    expect(people[wren]).to include(tips: 201)
  end

  it "leaves a tip with its seller when nobody is clocked in, and past tips when the rule changes" do
    rule(share_tips: true)
    sell(wren, tip: 100)
    clock_in(iris)
    rule(share_tips: false)
    sell(wren, tip: 50)
    expect([people[wren], people[iris]].map { it[:tips_due] }).to eq([150, 0])
  end

  it "takes a refund out of the tip last" do
    rule(share_tips: false)
    first = sell(wren, tip: 200)
    refund(first, 1_000)
    expect(people[wren]).to include(refunded: 1_000, tips: 200)
    refund(first, 150)
    expect(people[wren]).to include(amount: 1_200, refunded: 1_150, tips: 50, tips_due: 50)
  end

  it "leaves the tip whole when a code made the sale cheaper" do
    rule(share_tips: false)
    Discounts.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant,
                         terms: { code: "HALF", kind: "PERCENT", currency: "USD", percent_bps: 5_000, min_spend: 0 })
    order = sell(wren, tip: 200, code: "HALF")
    expect(people[wren]).to include(amount: 700, tips: 200)
    refund(order, 600)
    expect(people[wren]).to include(tips: 100)
  end

  it "splits any tip among any number without losing a cent" do
    at = now
    shifts = Array.new(7) { { staff_id: "p#{it}", location_id: nil, started_at: at - 10, ended_at: nil } }
    200.times do
      sale = { id: SecureRandom.uuid, share_tips: true, completed_at: at, location_id: nil, staff_id: "p1" }
      parts = described_class.split(sale, tip = rand(1..500), shifts.first(rand(1..7)))
      expect([parts.values.sum, parts.values.max - parts.values.min <= 1]).to eq([tip, true])
    end
  end
end
