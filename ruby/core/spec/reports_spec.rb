# frozen_string_literal: true

# Beside the packs, not in reports: it plays sales, refunds, disputes and
# payouts to the end, and moves them to other days as the database's owner.
RSpec.describe Reports, :db do
  let(:shop) { new_merchant(fee_bps: 290) }
  let(:buyer) { new_wallet(balance: 1_000_000) }
  let(:zone) { "America/New_York" }
  let(:today) { described_class::Rollup.state(db, shop)[:today] }
  let(:admin) { Sequel.connect(ENV.fetch("ADMIN_DATABASE_URL")) }
  let(:accounts) { db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: shop).select(:id) }

  before do
    skip "ADMIN_DATABASE_URL is not set" if ENV["ADMIN_DATABASE_URL"].to_s.empty?
    Merchants.set_time_zone!(db, merchant_id: shop, time_zone: zone)
  end

  # An old sale left behind would be due for release in another test.
  around do |example|
    example.run
    next if ENV["ADMIN_DATABASE_URL"].to_s.empty?

    own = journals
    [[Ledger::JOURNALS, :id], [Ledger::POSTINGS, :journal_id]].each do |table, id|
      admin[table].where(id => own).update(created_at: Sequel.function(:now))
    end
    admin.disconnect
  end

  # Whatever happened: the stored days, the live sums and the ledger agree.
  after do
    next if ENV["ADMIN_DATABASE_URL"].to_s.empty?

    live = whole
    described_class::Rollup.new(db, shop).call(seconds: 60)
    stored = whole
    raise "stored days differ from live ones" unless stored == live
    raise "the ledger differs" unless described_class.differences(db, shop).empty?

    totals = stored[:totals]
    balance = accounts.map { Ledger.balance(db, it[:id]) }.sum
    raise "#{totals} is not #{balance}" unless totals[:kept] - totals[:payouts] == balance

    # Selling a gift card is not a sale the tax office asks about, so it is in no rate.
    cards = db[Sequel[:reports][:items]].where(merchant_id: shop, kind: "GIFT_CARD").sum(:amount).to_i
    raise "items differ" unless stored[:taxes].sum { it[:sales] - it[:refunds] } + cards == totals[:sales] - totals[:refunds]

    held = %w[DAY MONTH].map { |by| books(by:).flat_map { it[:lines] }.sum { it[:account] == "BALANCE" ? it[:amount] : 0 } }
    raise "the books differ" unless held.uniq == [totals[:kept] - totals[:payout_fees]]

    described_class.statement(db, merchant_id: shop, from: today - 7, to: today - 1)
    same_in_clickhouse if clickhouse
  end

  # Every question there is.
  def questions
    asked = [{ channel: "TILL" }, { channel: "ONLINE" }, { location_id: described_class::NOWHERE }, { item_limit: 1 }]
            .map { |more| -> { whole(**more) } }
    asked + [[60, 0], [9, 1], [0, 0]].map { |days| days.map { today - it } }.flat_map do |from, to|
      [-> { report(from, to, compare_from: from - 7, compare_to: to - 7) },
       -> { described_class.statement(db, merchant_id: shop, from:, to:) },
       -> { books(from:, to:) }, -> { books(from:, to:, by: "MONTH") }]
    end
  end

  # Asks both databases everything.
  def same_in_clickhouse
    store = fill_clickhouse(shop)
    questions.each_with_index do |ask, index|
      ledger = ask.call
      copy = from_clickhouse(&ask)
      raise "question #{index}: ClickHouse says\n#{copy}\nand the ledger\n#{ledger}" unless copy == ledger
    end
    wrong = Reports::Analytics::Audit.new(db, client: clickhouse, log: ClickhouseHelpers::QUIET).call
    raise "the audit found something" if wrong.any?

    raise "nothing was checked" unless db[Sequel[:reports][:loads]].where(epoch: store.epoch).exclude(checked_at: nil).any?
  end

  def books(from: today - 60, to: today, **) = described_class.journal(db, merchant_id: shop, from:, to:, **)[:entries]
  def whole(**) = report(today - 60, today, **).except(:today)
  def report(from, to, **) = described_class.sales(db, merchant_id: shop, from:, to:, **)
  def key = SecureRandom.uuid

  # What the block does to the shop's money happens at this time of the shop's
  # day, or now if that is still to come: nobody reports on the future. Nothing
  # can happen on a day already worked out, so they are forgotten.
  def at(days_ago, time = "12:00")
    before = journals
    result = yield
    moment = db.get(Sequel.lit("LEAST((?::DATE + ?::TIME) AT TIME ZONE ?, now())", today - days_ago, time, zone))
    ids = journals - before
    db[described_class::SHOPS].where(merchant_id: shop).delete
    admin[Ledger::JOURNALS].where(id: ids).update(created_at: moment)
    admin[Ledger::POSTINGS].where(journal_id: ids).update(created_at: moment)
    result
  end

  def journals = db[Ledger::POSTINGS].where(ledger_account_id: accounts).distinct.select_map(:journal_id)

  def order(amount, lines: nil, intent: "CAPTURE")
    Orders.create(db, actor: "spec", key:, merchant_id: shop, intent:, amount: usd(amount), lines:)["id"]
  end

  def sell(amount, **)
    order(amount, **).tap { pay(it) }
  end

  def pay(order_id) = Payments.pay_with_wallet(db, actor: "spec", key:, order_id:, wallet_id: buyer)

  def refund(order_id, amount = nil) = Refunds.create_for_order(db, actor: "spec", key:, order_id:, amount: amount && usd(amount))

  # Stripe reports on a card payment.
  def card(attempt_id, status, amount, received: amount)
    Payments::CardPayments.apply_payment_intent(db, attempt_id:, source: "lookup", payment_intent: {
                                                  "id" => "pi_#{attempt_id.delete('-')[0, 24]}", "object" => "payment_intent",
                                                  "status" => status, "amount" => amount, "amount_received" => received,
                                                  "amount_capturable" => amount,
                                                  "currency" => "usd", "latest_charge" => "ch_#{attempt_id[0, 8]}",
                                                  "metadata" => { "jwallet_attempt_id" => attempt_id }
                                                })
  end

  def basket(*lines)
    Tax.save_rate(db, merchant_id: shop, name: "Sales tax", percent_ppm: 88_750) if Tax.settings(db,
                                                                                                 merchant_id: shop)[:rates].empty?
    Tax.quote(db, merchant: Merchants.find!(db, shop), lines:, inclusive: false)[:lines]
  end

  def sell_basket(*lines) = basket(*lines).then { |quoted| sell(quoted.sum { it[:amount] }, lines: quoted) }

  it "counts a sale on the day and hour of the shop's own clock" do
    at(3, "23:59:59") { sell(10_00) }
    at(2, "00:00") { sell(20_00) }
    expect(report(today - 3, today - 3)[:times].last).to include(key: "23", sales: 10_00)
    expect(report(today - 2, today - 2)[:times].first).to include(key: "00", sales: 20_00)
    days = report(today - 4, today - 1)[:times]
    expect(days.map { it[:key] }).to eq([4, 3, 2, 1].map { (today - it).iso8601 })
    expect(days.map { it[:sales] }).to eq([0, 10_00, 20_00, 0])
  end

  it "takes every cost off sales, and leaves out what only moves between the shop's own balances" do
    at(9) { sell(100_00) }
    at(8) { refund(sell(50_00), 20_00) }
    at(2) { Funds.release_pending(db, merchant_id: shop, currency: "USD") }
    expect(whole[:totals]).to include(orders: 2, sales: 150_00, refunds: 20_00, fees: 4_35, disputes: 0, other: 0, kept: 125_65)
    expect(whole[:methods]).to contain_exactly(include(key: "WALLET", sales: 150_00, refunds: 20_00, fees: 4_35))
  end

  # A deal of $55 for $50, half of it spent and some of that given back.
  def deal
    tx = ->(&work) { Jwallet::Shared::Db.transaction(db, &work) }
    sold, credit = tx.call { Prepaid.sell!(db, merchant_id: shop, kind: "DEAL", paid: usd(50_00), value: 55_00, name: "Deal") }
    at(6) { pay(sold[:id]) }
    spent = order(30_00).tap { |id| tx.call { Prepaid.put!(db, order_id: id, credit_ids: [credit[:id]]) } }
    at(5) { Payments.pay_with_prepaid(db, actor: "spec", key:, order_id: spent) }
    at(4) { refund(spent, 10_00) }
    sold[:id]
  end

  it "counts prepaid money when it is bought, and takes it off when it is spent" do
    sold = deal
    fees = whole[:totals][:fees]
    expect(whole[:totals]).to include(orders: 2, sales: 80_00, refunds: 10_00, prepaid: 20_00, other: 0, kept: 50_00 - fees)
    expect(whole[:methods]).to contain_exactly(include(key: "WALLET", sales: 50_00),
                                               include(key: "PREPAID", sales: 30_00, kept: 0))
    at(3) { refund(sold) }
    expect(whole[:totals]).to include(kept: 50_00 - fees - (35_00 * 50 / 55), other: 0)
  end

  it "says what was sold, with its tax" do
    at(5) do
      sell_basket({ kind: "SALE", name: "Bun", quantity: 2, amount: 7_00 },
                  { kind: "SALE", name: "Pie", quantity: 1, amount: 9_00 })
    end
    at(4) do
      sell_basket({ kind: "SALE", name: "Bun", quantity: 1, amount: 3_50 },
                  { kind: "TIP", name: "Tip", quantity: 1, amount: 1_00, tax_rate_id: Tax::UNTAXED })
    end
    found = whole
    expect(found[:items]).to match([include(name: "Bun", quantity: 3), include(name: "Pie", quantity: 1, amount: 9_80)])
    expect(found[:parts]).to include(tips: 1_00, tax: 1_42 + 31)
    expect(found[:taxes]).to match([include(name: "Sales tax", percent_ppm: 88_750, tax: 1_73),
                                    include(name: "", sales: 1_00, tax: 0)])
  end

  it "takes back exactly the tax that was charged, however an order is refunded" do
    id = at(6) do
      sell_basket({ kind: "SALE", name: "Bun", quantity: 1, amount: 3_33 },
                  { kind: "SALE", name: "Card", quantity: 1, amount: 1_01, tax_rate_id: Tax::UNTAXED })
    end
    [37, 1_11, 2, 95].each_with_index { |amount, i| at(5 - i) { refund(id, amount) } }
    at(1) { refund(id) }
    taxed, untaxed = whole[:taxes]
    expect(taxed).to include(refunds: taxed[:sales], tax_refunded: taxed[:tax], tax: 30)
    expect(untaxed).to include(refunds: 1_01, tax_refunded: 0)
    expect(whole[:parts]).to eq(tax: 0, tips: 0, shipping: 0)
  end

  it "keeps every total right for any mix of baskets and refunds" do
    random = Random.new(RSpec.configuration.seed)
    orders = Array.new(12) do |i|
      lines = Array.new(random.rand(1..4)) do |n|
        { kind: "SALE", name: "Item #{n}", quantity: 1, amount: random.rand(1..2_000), tax_rate_id: [nil, Tax::UNTAXED].sample(random:) }
      end
      at(random.rand(1..40), format("%02d:30", i)) { lines.sum { it[:amount] } < 50 ? sell(75) : sell_basket(*lines) }
    end
    20.times do
      at(random.rand(0..20)) { refund(orders.sample(random:), random.rand(1..900)) }
    rescue Refunds::NotRefundable, Refunds::InvalidRequest
      next
    end
    expect(whole[:totals]).to include(orders: 12)
  end

  describe "today" do
    # Where it is about noon now, so that today has hours that are over.
    let(:zone) { format("Etc/GMT%+d", Time.now.utc.hour - 12) }
    let(:kept) { db[described_class::HOURS].where(merchant_id: shop, day: today) }

    def rollup = db[described_class::SHOPS].where(merchant_id: shop)

    # The shops of other tests come first when they were never worked out.
    def sweep_all = 20.times { break if described_class.sweep(db, seconds: 10).zero? }

    it "adds up the hours that are over once, and only the rest each time" do
      sold = at(0, "03:00") { sell_basket({ kind: "SALE", name: "Tea", quantity: 2, amount: 10_00 }) }
      at(0, "04:00") { sell(3_00) }
      expect(whole[:totals]).to include(orders: 2)
      expect(kept.select_order_map(:hour)).to eq([3, 4])

      sell(7_00)
      refund(sold)
      now = whole
      expect(now[:totals]).to include(orders: 3, refunds: 10_89)
      expect(kept.count).to eq(2)
      rollup.delete
      expect(whole).to eq(now)
    end

    it "throws the hours away when the day is made whole" do
      at(0, "03:00") { sell(3_00) }
      whole
      rollup.update(built_through: today - 2)
      expect(whole[:totals]).to include(sales: 3_00)
      expect(kept.sum(:gross)).to eq(3_00)
    end

    it "makes the hours before anybody asks where the reports are read" do
      at(0, "03:00") { sell(3_00) }
      whole
      hour = rollup.get(:today_to)
      rollup.update(today_to: hour - 7_200, updated_at: Time.at(0))
      sweep_all
      expect(rollup.get(:today_to)).to eq(hour)
      rollup.update(today_to: hour - 7_200, updated_at: Time.at(0), read_at: Time.now - 100_000)
      sweep_all
      expect(rollup.get(:today_to)).to eq(hour - 7_200)
    end
  end

  it "leaves a shop to whoever is working it out, unless they never come back" do
    at(3) { sell(10_00) }
    row = db[described_class::SHOPS].where(merchant_id: shop)
    db[described_class::SHOPS].insert(merchant_id: shop, time_zone: "UTC", version: 0, taken_by: key,
                                      taken_until: Sequel.lit("now() + INTERVAL '1 minute'"))
    expect(described_class::Rollup.new(db, shop).call(seconds: 5)).to be(false)
    expect(row.get(:built_through)).to be_nil

    row.update(taken_until: Sequel.lit("now() - INTERVAL '1 second'"))
    expect(described_class::Rollup.new(db, shop).call(seconds: 5)).to be(true)
    expect(row.get(%i[taken_by taken_until])).to eq([nil, nil])
  end

  it "goes on by itself until every day is worked out, however many steps that takes" do
    stub_const("Reports::Rollup::CHANGES", 2)
    [9, 7, 4, 2].each { |days| at(days) { 2.times { sell(1_00) } } }
    expect(described_class::Rollup.new(db, shop).call(seconds: 60)).to be(true)
    expect(whole[:totals]).to include(sales: 8_00)
  end

  it "says there is more to do when a shop takes longer than a turn" do
    stub_const("Reports::Rollup::CHANGES", 2)
    [9, 5].each { |days| at(days) { 2.times { sell(1_00) } } }
    expect(described_class::Rollup.new(db, shop).call(seconds: 0)).to be_nil
    expect(described_class::Rollup.new(db, shop).call(seconds: 60)).to be(true)
  end

  it "works out finished days before anybody asks" do
    at(3) { sell(5_00) }
    expect(described_class.sweep(db, seconds: 0.5)).to be_positive
  end

  it "cuts what was sold in proportion when less was charged than ordered" do
    lines = basket({ kind: "SALE", name: "Table", quantity: 1, amount: 60_00 },
                   { kind: "SALE", name: "Chair", quantity: 2, amount: 40_01 })
    order_id = order(lines.sum { it[:amount] }, lines:, intent: "AUTHORIZE")
    attempt = Payments::CardPayments.start(db, actor: "spec", key:, order_id:, payment_method_id: "pm_card_visa")["attempt_id"]
    card(attempt, "requires_capture", 108_89)
    Payments::CardPayments.request_capture(db, actor: "spec", key:, order_id:)
    at(3) { card(attempt, "succeeded", 108_89, received: 50_00) }
    expect(whole[:totals]).to include(sales: 50_00, orders: 1)
    expect(whole[:items].sum { it[:amount] }).to eq(50_00)
    expect(whole[:parts][:tax]).to be_within(1).of(4_08)
    at(1) { refund(order_id) }
    expect(whole[:parts]).to include(tax: 0)
  end

  it "counts a sale paid in two ways once, and shows both" do
    owner = owner_of(buyer)
    order_id = order(30_00)
    FundingPlans.approve(db, actor: "spec", key:, order_id:, buyer_id: owner, wallet_id: buyer, wallet_amount: 10_00,
                             stripe_payment_method_id: "pm_card_visa", card_amount: 20_00)
    attempt = FundingPlans.execute(db, actor: "spec", key:, order_id:).dig("payment_attempt", "attempt_id")
    at(1) { card(attempt, "succeeded", 20_00) }
    expect(whole[:totals]).to include(orders: 1, sales: 30_00)
    expect(whole[:methods]).to match([include(key: "CARD", sales: 20_00), include(key: "WALLET", sales: 10_00)])
  end

  it "counts a reward when it is spent, not when it is set aside" do
    Rewards.set_program(db, merchant_id: shop, actor: "spec",
                            terms: { kind: "CASHBACK", currency: "USD", percent_bps: 1_000, min_purchase: 0, expiry_months: 6 })
    at(4) { sell(100_00) }
    expect(whole[:totals]).to include(rewards: 0, kept: 97_10)
    spent = order(20_00)
    at(3) { Payments.pay_with_wallet(db, actor: "spec", key:, order_id: spent, wallet_id: buyer, reward: 10_00) }
    expect(whole[:totals]).to include(sales: 120_00, rewards: 10_00)
    at(2) { refund(spent) }
    expect(whole[:totals]).to include(sales: 120_00, refunds: 20_00, rewards: 0)
  end

  it "counts a reward used with a card beside what the card paid" do
    Rewards.set_program(db, merchant_id: shop, actor: "spec",
                            terms: { kind: "CASHBACK", currency: "USD", percent_bps: 1_000, min_purchase: 0, expiry_months: 6 })
    at(4) { sell(100_00) }
    spent = order(30_00)
    at(3) do
      started = Payments::CardPayments.start(db, actor: "spec", key:, order_id: spent, payment_method_id: "pm_card_visa",
                                                 buyer_id: Wallet.find!(db, buyer)[:owner_id], reward: 10_00)
      card(started["attempt_id"], "succeeded", 20_00)
    end
    expect(whole[:totals]).to include(orders: 2, sales: 130_00, rewards: 10_00)
    expect(whole[:methods]).to include(include(key: "CARD", sales: 20_00), include(key: "REWARD", sales: 10_00, fees: 0))
    at(2) { refund(spent) }
    expect(whole[:totals]).to include(refunds: 30_00, rewards: 0)
  end

  it "shows a lost dispute with its fee, and what was paid out" do
    Payouts.destination_lookup = ->(_db, _id) { { stripe_account_id: "acct_spec", eligible: true, reasons: [] } }
    payment = at(20) { Payments.pay_with_wallet(db, actor: "spec", key:, order_id: order(40_00), wallet_id: buyer) }
    allow(Payments::CardPayments).to receive(:card_payment_for_intent)
      .and_return("payment_id" => payment["payment_id"], "merchant_id" => shop, "amount_minor" => 40_00, "currency" => "USD")
    dispute = { "id" => "dp_#{SecureRandom.hex(8)}", "object" => "dispute", "amount" => 40_00, "currency" => "usd",
                "charge" => "ch_1", "payment_intent" => "pi_#{SecureRandom.hex(8)}", "reason" => "fraudulent",
                "status" => "needs_response",
                "created" => Time.now.to_i, "balance_transactions" => [{ "id" => "txn_w", "amount" => -40_00, "fee" => 15_00 }] }
    at(12) { Disputes.apply_stripe_dispute(db, dispute:) }
    expect(whole[:totals]).to include(disputes: 15_00)
    at(10) { Disputes.apply_stripe_dispute(db, dispute: dispute.merge("status" => "lost")) }
    at(9) { sell(100_00) }
    at(5) { Funds.release_pending(db, merchant_id: shop, currency: "USD") }
    payout_id = at(4) { Payouts.create(db, actor: "spec", key:, merchant_id: shop, currency: "USD") }["payout_id"]
    Payouts.record_transfer(db, payout_id:, stripe_transfer_id: "tr_#{key}")
    Payouts.record_payout_sent(db, payout_id:, stripe_payout_id: "po_#{payout_id}")
    expect(whole[:totals]).to include(payouts: 0)
    at(3) { Payouts.mark_paid(db, payout_id:, stripe_payout_id: "po_#{payout_id}") }
    paid = Payouts.find!(db, payout_id)[:amount]
    expect(whole[:totals]).to include(sales: 140_00, disputes: 55_00, payouts: paid, other: 0)
    at(1) { Payouts.mark_failed(db, payout_id:, failure_code: "account_closed") }
    expect(whole[:totals]).to include(payouts: 0)
  ensure
    Payouts.destination_lookup = nil
  end

  it "compares a day so far with as much of the other day" do
    at(7, "00:00") { sell(5_00) }
    at(7, "23:59:59") { sell(9_00) }
    sell(1_00)
    skip "the shop's day is ending" if db.get(Sequel.lit("(now() AT TIME ZONE ?)::TIME > '23:59'", zone))
    found = report(today, today, compare_from: today - 7, compare_to: today - 7)
    expect(found[:totals]).to include(sales: 1_00)
    expect(found[:totals_before]).to include(sales: 5_00)
    whole_day = report(today - 1, today - 1, compare_from: today - 7, compare_to: today - 7)
    expect(whole_day[:totals_before]).to include(sales: 14_00)
  end

  it "narrows down to a place and a channel" do
    place = Locations.save(db, merchant_id: shop, name: "Harbour", address: "1 Quay")
    at(3) do
      Jwallet::Shared::Db.transaction(db) { Orders.create_within(db, merchant_id: shop, intent: "CAPTURE", amount: usd(8_00), location_id: place[:id]) }
                         .then { Payments.pay_with_wallet(db, actor: "spec", key:, order_id: it[:id], wallet_id: buyer) }
    end
    at(3) { sell(5_00) }
    expect(whole[:locations]).to match([include(key: place[:id], sales: 8_00),
                                        include(key: described_class::NOWHERE, sales: 5_00)])
    expect(whole(location_id: place[:id])).to include(totals: include(sales: 8_00), items: [include(amount: 8_00)])
    expect(whole(channel: "TILL")[:totals]).to include(sales: 0)
    expect { whole(channel: "FAX") }.to raise_error(described_class::InvalidRequest)
  end

  it "tells invoices and the online store from the shop's own website" do
    Tax.save_rate(db, merchant_id: shop, name: "Sales tax", percent_ppm: 100_000)
    fields = { customer_name: "Ada", customer_email: "ada@lowe.example", due_on: (Time.now.utc.to_date + 14).iso8601,
               lines: [{ name: "Garden plan", quantity: "1", price: 100_00 }], part_payments: true }
    draft = Invoices.create(db, actor: "spec", key:, merchant_id: shop, kind: "INVOICE", fields:)
    invoice = Invoices.send_out(db, merchant_id: shop, id: draft)
    # In two parts, which bring in the invoice's tax between them.
    [33_33, invoice[:total] - 33_33].each_with_index do |amount, i|
      at(9 - i) { pay(Invoices::Customer.open_order(db, code: invoice[:code], amount:)[:id]) }
    end

    bun = Catalog.save(db, merchant_id: shop, name: "Bun", price: 3_50, online: true)
    hours = Store::Calendar::DAYS.to_h { [it, [[0, 1440]]] }
    Store.save(db, merchant_id: shop, slug: "s-#{key[0, 8]}", hours:, address: "1 Elm St", published: true) => { slug: }
    lines = [{ item_id: bun[:id], choices: [], quantity: 2 }]
    code = Store::Pickups.place(db, actor: "spec", key:, slug:, lines:, subtotal: 7_70, customer: "Ines", follow_url: "http://x/o/")
    at(4) { pay(Store::Pickups.follow(db, code:)[:order_id]) }
    at(3) { sell(5_00) }

    expect(whole[:channels]).to match([include(key: "INVOICE", sales: invoice[:total]), include(key: "STORE"),
                                       include(key: "ONLINE", sales: 5_00)])
    expect(whole(channel: "INVOICE")).to include(taxes: [include(tax: invoice[:tax])])
    expect(whole(channel: "STORE")[:items]).to match([include(name: "Bun", quantity: 2)])
  end

  it "states what was held before and after, by where it was" do
    at(20) { sell(100_00) }
    at(5) { refund(sell(50_00), 20_00) }
    said = described_class.statement(db, merchant_id: shop, from: today - 10, to: today - 1)
    expect(said).to include(opening: 97_10, closing: 97_10 + 28_55, totals: include(sales: 50_00, refunds: 20_00, fees: 1_45),
                            accounts: [{ purpose: "pending", opening: 97_10, closing: 125_65 }])
    expect(described_class.statement(db, merchant_id: shop, from: today - 40, to: today - 30))
      .to include(opening: 0, closing: 0, accounts: [])
  end

  it "keeps the books: each day's entry adds up, with tax, tips and refunds in accounts of their own" do
    lines = [{ kind: "SALE", name: "Mug", quantity: 1, amount: 11_00, tax: 1_00, tax_name: "Sales tax", tax_ppm: 100_000 },
             { kind: "TIP", name: "Tip", quantity: 1, amount: 2_00, tax: 0 }]
    order = at(6) { sell(13_00, lines:) }
    at(3) { refund(order) }
    expect(books.map { it[:day] }).to eq([today - 6, today - 3])
    sold = books.first[:lines].to_h { [it[:account], it[:amount]] }
    expect(sold).to eq("BALANCE" => 12_62, "FEES" => 38, "SALES" => -10_00, "TIPS" => -2_00, "TAX" => -1_00)
    expect(books.last[:lines].map(&:values))
      .to eq([["BALANCE", "", -13_00], ["REFUNDS", "", 10_00], ["TIPS", "", 2_00], ["TAX", "Sales tax", 1_00]])
    whole = books(by: "MONTH")
    expect(whole.map { it[:day] }).to eq([today])
    expect(whole.first[:lines].map { it.values_at(:account, :amount) })
      .to eq([["BALANCE", -38], ["SALES", -10_00], ["REFUNDS", 10_00], ["FEES", 38]])
    expect { books(by: "WEEK") }.to raise_error(described_class::InvalidRequest)
  end

  it "owes in the books exactly what customers can still spend, and counts a deal's extra as given away" do
    sold = deal
    held = -> { books.flat_map { it[:lines] }.select { it[:account] == "GIFT_CARDS" }.sum { it[:amount] } }
    expect(books.first[:lines].map { it.values_at(:account, :amount) })
      .to eq([["BALANCE", 48_55], ["GIFT_CARDS", -55_00], ["REWARDS", 5_00], ["FEES", 1_45]])
    expect(held.call).to eq(-35_00)
    at(2) { refund(sold) }
    expect(held.call).to eq(0)
  end

  it "remembers how the shop's bookkeeping program names its accounts" do
    expect(Reports::Books.find(db, shop))
      .to include(program: "XERO", saved: false, accounts: include("SALES" => "200", "BALANCE" => ""))
    save = ->(**given) { Reports::Books.save(db, merchant_id: shop, program: "QUICKBOOKS", **given) }
    expect(save.call(accounts: { "SALES" => " Coffee sales " }))
      .to include(program: "QUICKBOOKS", saved: true, accounts: include("SALES" => "Coffee sales", "TAX" => ""))
    save.call(accounts: { "TAX" => "Sales Tax" })
    expect(Reports::Books.find(db, shop)[:accounts]).to include("SALES" => "", "TAX" => "Sales Tax")
    expect { save.call(accounts: { "PETTY" => "1" }) }.to raise_error(described_class::InvalidRequest)
    expect { save.call(accounts: { "TAX" => "a\nb" }) }.to raise_error(described_class::InvalidRequest)
  end

  it "is worked out again when the shop's clock changes" do
    at(5, "23:00") { sell(10_00) }
    described_class::Rollup.new(db, shop).call(seconds: 60)
    Merchants.set_time_zone!(db, merchant_id: shop, time_zone: "UTC")
    found = report(today - 4, today - 4)
    expect(found).to include(time_zone: "UTC", totals: include(sales: 10_00))
    Merchants.set_time_zone!(db, merchant_id: shop, time_zone: zone)
    expect { Merchants.set_time_zone!(db, merchant_id: shop, time_zone: "Mars/Base") }.to raise_error(Merchants::InvalidRequest)
  end

  it "works a day out once however many people look at the same moment" do
    at(40) { sell(10_00) }
    at(2) { sell(3_00) }
    results = race(6) { whole[:totals] }
    expect(results).to all(include(sales: 13_00, orders: 2))
    expect(db[described_class::HOURS].where(merchant_id: shop, type: "payment").sum(:gross)).to eq(13_00)
  end

  it "lists every change a page at a time, adding up to the report" do
    3.times { |i| at(5 - i) { sell(10_00) } }
    at(1) { refund(sell(6_00), 2_00) }
    rows = []
    after = nil
    loop do
      page = described_class.entries(db, merchant_id: shop, from: today - 6, to: today, after:, size: 2)
      rows.concat(page[:entries])
      after = page[:next] or break
    end
    expect(rows.map { it[:journal_id] }.uniq.size).to eq(5)
    expect(rows.sum { it[:net] }).to eq(whole[:totals][:kept])
    expect do
      described_class.entries(db, merchant_id: shop, from: today, to: today,
                                  after: "x")
    end.to raise_error(described_class::InvalidRequest)
  end

  it "refuses days that make no sense" do
    expect { report(today - 1_200, today) }.to raise_error(described_class::InvalidRequest)
    expect { described_class.sales(db, merchant_id: SecureRandom.uuid, from: today, to: today) }.to raise_error(Merchants::NotFound)
  end
end
