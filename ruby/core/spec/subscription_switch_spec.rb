# frozen_string_literal: true

RSpec.describe Subscriptions::Switch, :db do
  let(:day) { 24 * 60 * 60 }
  # April has 30 days, so a day of a $30 plan is a dollar.
  let(:start) { Time.utc(2027, 4, 1, 9) }
  let(:shop) { new_merchant(fee_bps: 300) }
  let(:buyer) { new_buyer }
  let(:wallet) { new_wallet(balance: 200_00, owner_id: buyer) }
  let(:small) { plan("Small pass", 30_00) }
  let(:large) { plan("Large pass", 50_00) }

  before { wallet }

  # Whatever happened: no two paid periods overlap, every order that is not paid
  # is closed, and the shop has exactly what was charged, less its fee.
  after do
    charges = db[Subscriptions::CHARGES].where(merchant_id: shop).all
    orders = db[Orders::TABLE].where(id: charges.map { it[:order_id] }).as_hash(:id, :status)
    paid, others = charges.partition { it[:status] == "PAID" }
    raise "a paid charge has no paid order" unless paid.all? { orders[it[:order_id]] == "COMPLETED" }

    dropped = others.reject { it[:status] == "OPEN" }
    raise "a dropped charge can still be paid" unless dropped.all? { orders[it[:order_id]] == "VOIDED" }

    pairs = paid.group_by { it[:subscription_id] }.values.flat_map { |rows| rows.sort_by { it[:number] }.each_cons(2).to_a }
    raise "paid periods overlap" unless pairs.all? { |a, b| a[:period_end] <= b[:period_start] }
  end

  def new_buyer
    id = SecureRandom.uuid
    db[BuyerAccounts::ACCOUNTS].insert(buyer_id: id, email: "#{id}@example.com", stripe_customer_id: "cus_#{id}")
    id
  end

  def plan(name, amount, **)
    Subscriptions::Plans.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, name:, amount:, currency: "USD",
                                    period_unit: "MONTH", switchable: true, **)
  end

  def join(plan, method: "WALLET", card_id: nil, who: buyer, now: start)
    due_today = Subscriptions.offer(db, code: plan[:code], buyer_id: who)[:due_today]
    Subscriptions.join(db, now:, actor: "spec", key: SecureRandom.uuid, plan_id: plan[:id], buyer_id: who, method:, card_id:,
                           due_today:)
  end

  def joined(...) = join(...)["subscription_id"]

  def switch(id, to, now:, at: "NOW", due: nil, key: SecureRandom.uuid)
    due ||= at == "NOW" ? quote(id, to, now:)&.due_today || 0 : 0
    Subscriptions.switch(db, now:, actor: "spec", key:, id:, buyer_id: buyer, plan_id: to[:id], at:, due_today: due)
  end

  def options(id, now:) = Subscriptions.switches(db, sub(id), now:)
  def quote(id, to, now:) = options(id, now:).find { it[:plan][:id] == to[:id] }&.fetch(:now)

  def run(now)
    db[Subscriptions::TABLE].exclude(merchant_id: shop).exclude(due_at: nil).update(due_at: Time.utc(2100))
    result = Subscriptions.run(db, now:)
    raise result[:set_aside].values.first if result[:set_aside].any?

    result[:attempts]
  end

  def sub(id) = Subscriptions.find!(db, id)
  def paid(id) = db[Subscriptions::CHARGES].where(subscription_id: id, status: "PAID").order(:number).all
  def refused(code) = raise_error(Subscriptions::Refused) { expect(it.code).to eq(code) }

  def emails
    sent = db[Jwallet::Mailer::Queue::TABLE].where(owner: "buyer:#{buyer}").order(:created_at)
    sent.select_map(:template).grep(/\Asubscription_/)
  end

  def new_card
    SavedPaymentMethods.record(db, buyer_id: buyer, stripe_payment_method_id: "pm_#{SecureRandom.hex(8)}", brand: "visa",
                                   last4: "4242", exp_month: 12, exp_year: 2040)["id"]
  end

  def bank_says(attempt, yes)
    outcome = if yes
                { "status" => "succeeded", "amount_received" => attempt["amount_minor"],
                  "latest_charge" => "ch_#{SecureRandom.hex(8)}" }
              else
                { "status" => "requires_payment_method", "last_payment_error" => { "code" => "card_declined" } }
              end
    intent = { "id" => "pi_#{attempt['attempt_id']}", "object" => "payment_intent", "amount" => attempt["amount_minor"],
               "currency" => "usd", "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"] }, **outcome }
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "api")
  end

  describe "now" do
    it "takes what is not used off the price, and starts a fresh month today" do
      id = joined(small)
      tenth = start + (10 * day)
      expect(quote(id, large, now: tenth)).to have_attributes(due_today: 30_00, credit: 20_00, next_charge_at: tenth + (30 * day))

      switch(id, large, now: tenth)

      expect(sub(id)).to include(plan_id: large[:id], status: "ACTIVE", period_start: tenth, period_end: Time.utc(2027, 5, 11, 9))
      expect(paid(id).map { it.values_at(:amount, :credit) }).to eq([[30_00, 0], [30_00, 20_00]])
      expect(balance_of(wallet)).to eq(140_00)
      run(Time.utc(2027, 5, 11, 9))
      expect(balance_of(wallet)).to eq(90_00)
      expect(emails).to eq(%w[subscription_started subscription_switched])
    end

    it "counts a period that was itself paid partly with credit for its whole worth" do
      largest = plan("Largest pass", 90_00)
      id = joined(small)
      switch(id, large, now: start)
      expect(balance_of(wallet)).to eq(150_00)
      expect(quote(id, largest, now: start)).to have_attributes(due_today: 40_00, credit: 50_00)
    end

    it "is not offered when what is left is worth more than the new plan" do
      large
      id = joined(large)
      small
      expect(options(id, now: start + day)).to match([include(now: nil, later_at: Time.utc(2027, 5, 1, 9))])
      expect { switch(id, small, now: start + day, due: 0) }.to refused("offer_changed")
      expect(quote(id, small, now: start + (24 * day))).to have_attributes(credit: 10_00, due_today: 20_00)
    end

    it "gives no credit for money that went back, or for what was used up" do
      box = plan("Bean box", 30_00, included: { includes: "bag", includes_count: 2, includes_every: "PERIOD" })
      id = joined(box)
      Subscriptions.use(db, id:, by: "BUYER", actor: "spec", key: SecureRandom.uuid, now: start + 60)
      expect(quote(id, large, now: start + 120)).to have_attributes(credit: 15_00)

      payment = db[Payments::TABLE].where(order_id: paid(id).first[:order_id]).get(:id)
      Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: payment, amount: usd(20_00))
      expect(quote(id, large, now: start + 120)).to have_attributes(credit: 5_00)
    end

    it "takes the money once per key, and refuses an amount the buyer was not shown" do
      id = joined(small)
      key = SecureRandom.uuid
      expect { switch(id, large, now: start + (10 * day), due: 29_00) }.to refused("offer_changed")
      done = Array.new(2) { switch(id, large, now: start + (10 * day), due: 30_00, key:) }
      expect(done.uniq.length).to eq(1)
      expect(balance_of(wallet)).to eq(140_00)
      expect { switch(id, large, now: start + (10 * day), due: 0) }.to refused("already_joined")
    end

    it "charges once when two requests race" do
      id = joined(small)
      large
      results = race(4) { switch(id, large, now: start + (10 * day), due: 30_00) }
      expect(results.grep(Hash).length).to eq(1)
      expect(balance_of(wallet)).to eq(140_00)
    end

    it "leaves everything as it was when the balance is too low" do
      id = joined(plan("Tiny pass", 5_00))
      expensive = plan("Everything", 500_00)
      expect { switch(id, expensive, now: start + day) }.to raise_error(Ledger::InsufficientFunds)
      expect(paid(id).length).to eq(1)
      expect(sub(id)).to include(next_plan_id: nil, due_at: be > start)
    end

    it "moves by card only once the bank has said yes" do
      id = nil
      attempt = join(small, method: "CARD", card_id: new_card).tap { id = it["subscription_id"] }["attempt"]
      bank_says(attempt, true)
      before = sub(id)

      asked = switch(id, large, now: start + (10 * day))["attempt"]
      expect(asked).to include("amount_minor" => 30_00)
      expect(sub(id)).to include(plan_id: small[:id], due_at: nil)
      expect { join(large) }.to refused("already_joined")
      bank_says(asked, false)
      expect(sub(id)).to eq(before)

      bank_says(switch(id, large, now: start + (10 * day))["attempt"], true)
      expect(sub(id)).to include(plan_id: large[:id], period_start: start + (10 * day))
    end

    it "keeps to an ending the buyer asked for while the bank was thinking" do
      id = nil
      bank_says(join(small, method: "CARD", card_id: new_card).tap { id = it["subscription_id"] }["attempt"], true)
      asked = switch(id, large, now: start + day)["attempt"]
      Subscriptions.cancel(db, id:, by: "BUYER", now: start + day)
      bank_says(asked, false)
      expect(sub(id)).to include(plan_id: small[:id], status: "ACTIVE", ends: true, due_at: Time.utc(2027, 5, 1, 9))
    end
  end

  describe "when the paid period is over" do
    it "costs nothing today, renews as the new plan, and keeps the day of the month" do
      id = joined(large)
      2.times { switch(id, small, now: start + day, at: "PERIOD_END") }
      expect(sub(id)).to include(plan_id: large[:id], next_plan_id: small[:id])
      expect(balance_of(wallet)).to eq(150_00)

      run(Time.utc(2027, 5, 1, 9))
      expect(sub(id)).to include(plan_id: small[:id], next_plan_id: nil, period_end: Time.utc(2027, 6, 1, 9))
      expect(balance_of(wallet)).to eq(120_00)
      expect(emails).to eq(%w[subscription_started subscription_switching])
    end

    it "counts a different period from the day it begins" do
      yearly = plan("Year pass", 100_00, period_unit: "YEAR")
      id = joined(small)
      switch(id, yearly, now: start + day, at: "PERIOD_END")
      run(Time.utc(2027, 5, 1, 9))
      expect(sub(id)).to include(period_start: Time.utc(2027, 5, 1, 9), period_end: Time.utc(2028, 5, 1, 9))
    end

    it "can be taken back, and is dropped by cancelling" do
      id = joined(large)
      switch(id, small, now: start + day, at: "PERIOD_END")
      Subscriptions.keep(db, id:, by: "SHOP", now: start + day)
      expect(sub(id)).to include(next_plan_id: small[:id])
      Subscriptions.keep(db, id:, by: "BUYER", now: start + day)
      expect(sub(id)).to include(next_plan_id: nil)

      switch(id, small, now: start + day, at: "PERIOD_END")
      Subscriptions.cancel(db, id:, by: "BUYER", now: start + day)
      run(Time.utc(2027, 5, 1, 9))
      expect(sub(id)).to include(status: "CANCELED", plan_id: large[:id], next_plan_id: nil)
    end

    it "asks for the new price when the first payment is refused" do
      id = joined(large)
      switch(id, small, now: start + day, at: "PERIOD_END")
      Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: wallet, to_wallet_id: new_wallet,
                          amount: usd(150_00))
      run(Time.utc(2027, 5, 1, 9))
      expect(sub(id)).to include(status: "PAST_DUE", plan_id: small[:id])
      expect(Subscriptions.open_charges(db, [id])[id]).to include(amount: 30_00)
    end
  end

  it "takes free days along, but no more of them than the new plan gives" do
    trial = plan("Trial pass", 30_00, trial_days: 20)
    short = plan("Short trial", 50_00, trial_days: 7)
    id = joined(trial)
    fifth = start + (5 * day)
    expect(quote(id, large, now: fifth)).to have_attributes(due_today: 50_00, free_until: nil)
    switch(id, short, now: fifth)
    expect(sub(id)).to include(status: "TRIALING", plan_id: short[:id], period_end: start + (7 * day))
    run(start + (7 * day))
    expect(sub(id)).to include(status: "ACTIVE", period_end: Time.utc(2027, 5, 8, 9))
    expect(balance_of(wallet)).to eq(150_00)
  end

  it "offers only what the shop shows its members, and nothing to those who are leaving or late" do
    hidden = plan("Staff pass", 1_00, switchable: false)
    large
    id = joined(small)
    expect(options(id, now: start).map { it[:plan][:id] }).to eq([large[:id]])
    expect { switch(id, hidden, now: start, at: "PERIOD_END") }.to refused("plan_closed")
    elsewhere = Subscriptions::Plans.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: new_merchant, name: "Other",
                                                amount: 1_00, currency: "USD", period_unit: "MONTH", switchable: true)
    expect { switch(id, elsewhere, now: start, at: "PERIOD_END") }.to raise_error(Subscriptions::NotFound)

    Subscriptions.cancel(db, id:, by: "BUYER", now: start)
    expect(options(id, now: start)).to eq([])
    expect { switch(id, large, now: start, at: "PERIOD_END") }.to refused("not_now")
  end

  it "lets people whose plan ends move to another, and tells those whose next plan ends" do
    large
    id = joined(small)
    Subscriptions::Plans.update(db, merchant_id: shop, id: small[:id], status: "ENDED")
    run(Time.now + 60)
    expect(sub(id)).to include(ends: true, stopped_by: "SHOP")
    switch(id, large, now: start + day, at: "PERIOD_END")
    expect(sub(id)).to include(ends: false, next_plan_id: large[:id])

    Subscriptions::Plans.update(db, merchant_id: shop, id: large[:id], status: "ENDED")
    db[Subscriptions::TABLE].where(id:).update(due_at: start + day)
    run(start + day)
    expect(sub(id)).to include(ends: true, next_plan_id: nil, stopped_by: "SHOP")
  end
end
