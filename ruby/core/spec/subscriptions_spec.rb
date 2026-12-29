# frozen_string_literal: true

RSpec.describe Subscriptions, :db do
  let(:day) { 24 * 60 * 60 }
  # A 31st, so every month has something to get wrong.
  let(:start) { Time.utc(2027, 1, 31, 9, 30) }
  let(:shop) { new_merchant(fee_bps: 300) }
  let(:buyer) { new_buyer }
  let(:wallet) { new_wallet(balance: 100_00, owner_id: buyer) }
  let(:monthly) { plan }

  before { wallet }

  # Whatever happened: one paid charge per period, each with a completed order
  # and one payment; nothing left to pay once it is over; balanced journals.
  after do
    ids = db[Subscriptions::TABLE].where(merchant_id: shop).select_map(:id)
    charges = db[Subscriptions::CHARGES].where(subscription_id: ids).all
    orders = db[Orders::TABLE].where(id: charges.map { it[:order_id] }).as_hash(:id, :status)
    paid = charges.select { it[:status] == "PAID" }
    raise "a period was paid twice" unless paid.uniq { it.values_at(:subscription_id, :number) }.length == paid.length
    raise "a paid charge has no paid order" unless paid.all? { orders[it[:order_id]] == "COMPLETED" }

    dropped = charges.select { it[:status] == "FAILED" }
    raise "a dropped charge can still be paid" unless dropped.all? { orders[it[:order_id]] == "VOIDED" }

    taken = db[Payments::TABLE].where(order_id: orders.keys).group_and_count(:order_id).map(:count)
    raise "an order was paid twice" unless taken.all?(1)

    neighbours = paid.sort_by { it[:number] }.group_by { it[:subscription_id] }.values.flat_map { it.each_cons(2).to_a }
    raise "paid periods overlap" unless neighbours.all? { |a, b| a[:period_end] <= b[:period_start] }

    over = db[Subscriptions::TABLE].where(id: ids, status: "CANCELED").select_map(:id)
    raise "a charge outlived its subscription" if charges.any? { it[:status] == "OPEN" && over.include?(it[:subscription_id]) }
  end

  def new_buyer
    id = SecureRandom.uuid
    db[BuyerAccounts::ACCOUNTS].insert(buyer_id: id, email: "#{id}@example.com", stripe_customer_id: "cus_#{id}")
    id
  end

  def new_card(owner = buyer)
    SavedPaymentMethods.record(db, buyer_id: owner, stripe_payment_method_id: "pm_#{SecureRandom.hex(8)}", brand: "visa",
                                   last4: "4242", exp_month: 12, exp_year: 2040)["id"]
  end

  def plan(**changes)
    Subscriptions::Plans.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: shop, name: "Coffee pass",
                                    amount: 25_00, currency: "USD", period_unit: "MONTH", **changes)
  end

  def join(on = monthly, who: buyer, method: "WALLET", card_id: nil, due_today: nil, key: SecureRandom.uuid, now: start)
    due_today ||= described_class.offer(db, code: on[:code], buyer_id: who)[:due_today]
    described_class.join(db, now:, actor: "spec", key:, plan_id: on[:id], buyer_id: who, method:, card_id:, due_today:)
  end

  def joined(...) = join(...)["subscription_id"]

  def pay(id, now:, amount: 25_00, key: SecureRandom.uuid)
    described_class.pay(db, now:, actor: "spec", key:, id:, buyer_id: buyer, amount:)
  end

  # Other specs' subscriptions share the database, so runs look only at ours.
  def only_ours!
    db[Subscriptions::TABLE].exclude(merchant_id: shop).exclude(due_at: nil).update(due_at: Time.utc(2100))
  end

  def run(now)
    only_ours!
    result = described_class.run(db, now:)
    raise result[:set_aside].values.first if result[:set_aside].any?

    result[:attempts]
  end

  # Every day from one time to another, as the schedule would.
  def live(from, to)
    now = from
    while now <= to
      run(now)
      now += day
    end
  end

  def sub(id) = described_class.find!(db, id)
  def charges(id) = described_class.charges(db, id).sort_by { it[:created_at] }

  def broke!
    Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: wallet, to_wallet_id: new_wallet,
                        amount: usd(balance_of(wallet)))
  end

  def top_up!(amount) = Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(amount))

  def bank_says(attempt, code: nil)
    outcome = if code
                { "status" => "requires_payment_method",
                  "last_payment_error" => { "code" => "card_declined", "decline_code" => code } }
              else
                { "status" => "succeeded", "amount_received" => attempt["amount_minor"],
                  "latest_charge" => "ch_#{SecureRandom.hex(8)}" }
              end
    intent = { "id" => "pi_#{attempt['attempt_id']}", "object" => "payment_intent", "amount" => attempt["amount_minor"],
               "currency" => "usd", "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"] }, **outcome }
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "api")
  end

  def emails(who = buyer)
    sent = db[Jwallet::Mailer::Queue::TABLE].where(owner: "buyer:#{who}").order(:created_at).select_map(:template)
    sent.grep(/\Asubscription_/)
  end

  def events(id)
    db[Jwallet::Shared::Outbox::TABLE].where(partition_key: id).order(:created_at).select_map(:event_type)
  end

  it "lets many people join at the same moment, whatever else they have" do
    others = Array.new(3) { plan(name: "Plan #{it}") }
    people = Array.new(8) { new_buyer.tap { |id| new_wallet(balance: 200_00, owner_id: id) } }
    ids = others.flat_map { |on| people.map { |who| Thread.new { joined(on, who:) } }.map(&:value) }
    expect(db[Subscriptions::TABLE].where(id: ids, status: "ACTIVE").count).to eq(24)
  end

  describe "joining and renewing from the balance" do
    it "charges today and then once a month, keeping to the 31st" do
      id = joined
      expect(sub(id)).to include(status: "ACTIVE", period_start: start, period_end: Time.utc(2027, 2, 28, 9, 30))
      expect(balance_of(wallet)).to eq(75_00)

      live(start, Time.utc(2027, 4, 15, 12))

      expect(charges(id).map { it[:period_start].utc.to_date.iso8601 }).to eq(%w[2027-01-31 2027-02-28 2027-03-31])
      expect(sub(id)).to include(status: "ACTIVE", period_end: Time.utc(2027, 4, 30, 9, 30))
      expect(balance_of(wallet)).to eq(25_00)
      expect(Funds.merchant_pending_balance(db, shop, "USD")).to eq(3 * (25_00 - 75))
      expect(emails).to eq(%w[subscription_started])
      expect(events(id)).to eq(%w[subscription.created subscription.renewed subscription.renewed])
    end

    it "takes the money once per key, and once per period however often it runs" do
      key = SecureRandom.uuid
      first = join(key:, due_today: 25_00)
      expect(join(key:, due_today: 25_00)).to eq(first)
      expect(balance_of(wallet)).to eq(75_00)

      due = Time.utc(2027, 2, 28, 9, 30)
      run(start)
      race(4) { described_class.run(db, now: due + 1) }
      expect(balance_of(wallet)).to eq(50_00)
    end

    it "lets a buyer join a plan once, even when two requests race" do
      monthly
      results = race(4) { join(due_today: 25_00) }
      expect(results.grep(Hash).length).to eq(1)
      expect(results.grep(Subscriptions::Refused).map(&:code).uniq).to eq(%w[already_joined])
      expect(balance_of(wallet)).to eq(75_00)
    end

    it "leaves nothing behind when the balance is too low, and says no for good for that key" do
      broke!
      key = SecureRandom.uuid
      expect { join(key:) }.to raise_error(Ledger::InsufficientFunds)
      top_up!(50_00)
      expect { join(key:) }.to raise_error(Ledger::InsufficientFunds)
      expect(db[Subscriptions::TABLE].where(buyer_id: buyer).count).to eq(0)
      expect(sub(joined)).to include(status: "ACTIVE")
    end

    it "refuses a price the buyer was not shown, and a plan that is closed" do
      expect { join(due_today: 1) }.to raise_error(Subscriptions::Refused) { expect(it.code).to eq("offer_changed") }
      Subscriptions::Plans.update(db, merchant_id: shop, id: monthly[:id], status: "CLOSED")
      expect { join }.to raise_error(Subscriptions::Refused) { expect(it.code).to eq("plan_closed") }
    end

    it "never bills for time that has passed" do
      id = joined
      late = Time.utc(2027, 6, 10, 8)
      run(late)
      run(late)
      expect(charges(id).length).to eq(2)
      expect(sub(id)).to include(period_start: late, period_end: Time.utc(2027, 7, 10, 8))
    end
  end

  describe "a free trial" do
    let(:monthly) { plan(trial_days: 14) }

    it "takes nothing, gives three days' notice, then charges" do
      id = joined
      ends_at = start + (14 * day)
      expect(sub(id)).to include(status: "TRIALING", period_end: ends_at, due_at: ends_at - (3 * day))
      live(start, ends_at - 1)
      expect(balance_of(wallet)).to eq(100_00)
      expect(emails).to eq(%w[subscription_started subscription_reminder])

      run(ends_at)
      expect(sub(id)).to include(status: "ACTIVE", period_start: ends_at)
      expect(balance_of(wallet)).to eq(75_00)
    end

    it "costs nothing when cancelled in time, and is given once per shop" do
      id = joined
      described_class.cancel(db, id:, by: "BUYER", now: start + day)
      expect(sub(id)).to include(status: "TRIALING", ends: true)
      live(start + day, start + (20 * day))
      expect(sub(id)).to include(status: "CANCELED", cancel_reason: "requested", stopped_by: "BUYER")
      expect(balance_of(wallet)).to eq(100_00)

      other = plan(name: "Tea pass", trial_days: 30)
      expect(described_class.offer(db, code: other[:code], buyer_id: buyer)).to include(trial: false, due_today: 25_00)
      expect(described_class.offer(db, code: other[:code], buyer_id: new_buyer)).to include(trial: true, due_today: 0)
    end
  end

  describe "a refused renewal" do
    let(:renewal) { Time.utc(2027, 2, 28, 9, 30) }

    it "is tried for a week, then ends the subscription and leaves nothing to pay" do
      id = joined
      broke!
      live(start, renewal)
      expect(sub(id)).to include(status: "PAST_DUE", due_at: renewal + day)
      tried = (0..8).filter_map do |n|
        before = charges(id).last[:tries]
        run(renewal + (n * day))
        n if charges(id).last[:tries] != before
      end
      expect(tried).to eq([1, 3, 5, 7])
      expect(sub(id)).to include(status: "CANCELED", cancel_reason: "payment_failed", stopped_by: "JWALLET")
      expect(charges(id).last).to include(status: "FAILED", tries: 5, failure_code: "insufficient_funds")
      expect(emails).to eq(%w[subscription_started
                              subscription_balance_low] + (["subscription_payment_failed"] * 4) + %w[subscription_ended])
      top_up!(100_00)
      run(renewal + (30 * day))
      expect(balance_of(wallet)).to eq(100_00)
    end

    it "recovers when the money arrives, for the same period" do
      id = joined
      broke!
      run(renewal - (2 * day))
      run(renewal)
      top_up!(40_00)
      run(renewal + day)
      expect(sub(id)).to include(status: "ACTIVE", period_start: renewal, period_end: Time.utc(2027, 3, 31, 9, 30))
      expect(described_class.results(db, shop, now: Time.now + 60)).to include(recovered: 25_00, monthly: 25_00, active: 1)
    end

    it "is paid at once when the buyer pays by hand" do
      id = joined
      broke!
      run(renewal - (2 * day))
      run(renewal)
      expect { pay(id, now: renewal + 60) }.to raise_error(Ledger::InsufficientFunds)
      expect(sub(id)).to include(status: "PAST_DUE", due_at: renewal + day)
      top_up!(40_00)
      pay(id, now: renewal + 120)
      expect(sub(id)).to include(status: "ACTIVE", period_start: renewal)
    end

    it "falls back to the card" do
      id = joined(card_id: new_card)
      broke!
      attempts = run(renewal)
      expect(attempts).to match([include("recurring" => "RENEWAL", "amount_minor" => 25_00, "buyer_id" => buyer)])
      expect(sub(id)).to include(status: "ACTIVE", due_at: nil)
      bank_says(attempts.first)
      expect(sub(id)).to include(status: "ACTIVE", period_start: renewal, due_at: Time.utc(2027, 3, 31, 9, 30))
    end
  end

  describe "a card" do
    let(:renewal) { Time.utc(2027, 2, 28, 9, 30) }
    let(:card) { new_card }

    def joined_by_card
      started = join(method: "CARD", card_id: card)
      expect(sub(started["subscription_id"])[:status]).to eq("JOINING")
      expect(started["attempt"]).to include("recurring" => "SETUP", "stripe_customer_id" => "cus_#{buyer}")
      bank_says(started["attempt"])
      started["subscription_id"]
    end

    it "starts the subscription once the bank has said yes" do
      id = joined_by_card
      expect(sub(id)).to include(status: "ACTIVE", due_at: renewal)
      bank_says(run(renewal).first)
      expect(charges(id).map { it[:status] }).to eq(%w[PAID PAID])
    end

    it "never starts it when the first payment is refused, and the buyer may try again" do
      started = join(method: "CARD", card_id: card)
      bank_says(started["attempt"], code: "generic_decline")
      expect(sub(started["subscription_id"])).to include(status: "CANCELED", cancel_reason: "first_payment_failed")
      expect(described_class.of_buyer(db, buyer)).to eq([])
      expect(described_class.list(db, merchant_id: shop).first).to eq([])
      expect(emails).to eq([])
      expect(sub(joined)).to include(status: "ACTIVE")
    end

    it "is not tried again when it can never work, but another card is, at once" do
      id = joined_by_card
      bank_says(run(renewal).first, code: "expired_card")
      expect(sub(id)).to include(status: "PAST_DUE", due_at: renewal + (7 * day))
      live(renewal + day, renewal + (6 * day))
      expect(charges(id).last[:tries]).to eq(1)

      described_class.pay_with(db, id:, method: "CARD", card_id: new_card, now: renewal + (6 * day))
      bank_says(run(renewal + (6 * day)).first)
      expect(sub(id)).to include(status: "ACTIVE", period_start: renewal)
    end

    it "ends when a card that can never work is not replaced" do
      id = joined_by_card
      bank_says(run(renewal).first, code: "stolen_card")
      live(renewal, renewal + (8 * day))
      expect(sub(id)).to include(status: "CANCELED", cancel_reason: "payment_failed")
    end

    it "that was removed counts as refused" do
      id = joined_by_card
      SavedPaymentMethods.remove(db, buyer_id: buyer, id: card)
      expect(run(renewal)).to eq([])
      expect(charges(id).last).to include(failure_code: "card_removed")
      expect { pay(id, now: renewal + 60) }.to raise_error(Subscriptions::Refused) { expect(it.code).to eq("card_unusable") }
    end

    it "of somebody else cannot be used" do
      theirs = new_card(new_buyer)
      expect { join(method: "CARD", card_id: theirs) }.to raise_error(Subscriptions::Refused) { expect(it.code).to eq("card_unusable") }
    end

    it "payment under way when the buyer cancels is honoured, whichever way it ends" do
      id = joined_by_card
      attempt = run(renewal).first
      described_class.cancel(db, id:, by: "BUYER", now: renewal + 1)
      bank_says(attempt)
      expect(sub(id)).to include(status: "ACTIVE", ends: true, period_start: renewal)

      described_class.keep(db, id:, by: "BUYER", now: renewal + 2)
      attempt = run(Time.utc(2027, 3, 31, 9, 30)).first
      described_class.cancel(db, id:, by: "BUYER", now: renewal + 1)
      bank_says(attempt, code: "generic_decline")
      expect(sub(id)).to include(status: "CANCELED", cancel_reason: "requested", stopped_by: "BUYER")
    end
  end

  describe "stopping" do
    let(:renewal) { Time.utc(2027, 2, 28, 9, 30) }

    it "keeps what was paid for, can be taken back, and is final after that" do
      id = joined
      2.times { described_class.cancel(db, id:, by: "BUYER", now: start + day) }
      described_class.keep(db, id:, by: "BUYER", now: start + (2 * day))
      expect(sub(id)).to include(ends: false, stopped_by: nil)
      described_class.cancel(db, id:, by: "BUYER", now: start + (3 * day))
      live(start + (3 * day), renewal + day)
      expect(sub(id)).to include(status: "CANCELED", due_at: nil)
      expect(balance_of(wallet)).to eq(75_00)
      expect { described_class.keep(db, id:, by: "BUYER") }.to raise_error(Subscriptions::Refused)
      expect(sub(joined(now: renewal + (2 * day)))).to include(status: "ACTIVE")
    end

    it "cannot be undone by the other side" do
      id = joined
      described_class.cancel(db, id:, by: "SHOP", now: start)
      expect { described_class.keep(db, id:, by: "BUYER") }.to raise_error(Subscriptions::Refused) { expect(it.code).to eq("not_theirs") }
      described_class.cancel(db, id:, by: "SHOP", at_once: true, now: start + 1)
      expect(sub(id)).to include(status: "CANCELED", stopped_by: "SHOP")
    end

    it "pauses from the end of the period, says so before it goes on, and starts a fresh period" do
      id = joined
      described_class.pause(db, id:, by: "BUYER", months: 2, now: start + day)
      live(start + day, renewal + day)
      expect(sub(id)).to include(status: "PAUSED", resumes_at: Time.utc(2027, 4, 28, 9, 30))
      live(renewal + day, Time.utc(2027, 4, 27))
      expect(balance_of(wallet)).to eq(75_00)
      expect(emails).to eq(%w[subscription_started subscription_pausing subscription_reminder])
      now = Time.utc(2027, 4, 29)
      run(now)
      expect(sub(id)).to include(status: "ACTIVE", period_start: now, resumes_at: nil, stopped_by: nil)
      expect(balance_of(wallet)).to eq(50_00)
    end

    it "lets the buyer resume early by paying, and stays paused when that fails" do
      id = joined
      described_class.pause(db, id:, by: "BUYER", now: start + day)
      live(start + day, renewal + day)
      expect(sub(id)).to include(status: "PAUSED", due_at: nil)
      card = new_card
      described_class.pay_with(db, id:, method: "CARD", card_id: card)
      bank_says(pay(id, now: renewal + (3 * day))["attempt"], code: "generic_decline")
      expect(sub(id)).to include(status: "PAUSED", due_at: nil)
      described_class.pay_with(db, id:, method: "WALLET")
      pay(id, now: renewal + (4 * day))
      expect(sub(id)).to include(status: "ACTIVE", period_start: renewal + (4 * day))
    end

    it "tells everybody on a plan that ends, and charges nobody again" do
      id = joined
      Subscriptions::Plans.update(db, merchant_id: shop, id: monthly[:id], status: "ENDED")
      run(Time.now)
      expect(sub(id)).to include(status: "ACTIVE", ends: true, stopped_by: "SHOP")
      expect(emails).to eq(%w[subscription_started subscription_ending])
      expect { described_class.keep(db, id:, by: "SHOP") }.to raise_error(Subscriptions::Refused)
      live(renewal, renewal + day)
      expect(sub(id)).to include(status: "CANCELED")
      expect(balance_of(wallet)).to eq(75_00)
    end

    it "ends it instead of charging a buyer who disputed a payment" do
      id = joined
      payment = db[Payments::TABLE].where(order_id: charges(id).first[:order_id]).first
      allow(Disputes).to receive(:refund_blocker).with(db, [payment[:id]]).and_return("disputed")
      run(renewal)
      expect(sub(id)).to include(status: "CANCELED", cancel_reason: "disputed")
    end
  end

  it "puts the plan on the order, with the shop's sales tax inside the price" do
    Tax.save_rate(db, merchant_id: shop, name: "Sales tax", percent_ppm: 88_750)
    joined
    order = db[Orders::TABLE].where(merchant_id: shop).first
    expect(Orders.lines(db, order[:id])).to contain_exactly(include(kind: "SALE", name: "Coffee pass", amount: 25_00, tax: 2_04))
  end

  it "waits, blaming nobody, while the shop cannot take payments, then gives up" do
    id = joined
    db[Merchants::TABLE].where(id: shop).update(status: "SUSPENDED")
    renewal = Time.utc(2027, 2, 28, 9, 30)
    live(renewal, renewal + (13 * day))
    expect(sub(id)).to include(status: "ACTIVE")
    live(renewal + (14 * day), renewal + (16 * day))
    expect(sub(id)).to include(status: "CANCELED", cancel_reason: "shop_unavailable")
  end

  it "does not let one that cannot be handled hold up the others" do
    broken = joined
    fine = joined(plan(name: "Tea pass"))
    renewal = Time.utc(2027, 2, 28, 9, 30)
    allow(Orders).to receive(:create_within).and_wrap_original do |original, *args, **options|
      raise "boom" if options[:merchant_reference] == "Coffee pass"

      original.call(*args, **options)
    end
    only_ours!
    result = described_class.run(db, now: renewal)
    expect(result[:set_aside].keys).to eq([broken])
    expect(sub(broken)).to include(due_at: renewal + 3600, set_aside_at: renewal)
    expect(sub(fine)).to include(period_start: renewal)
  end

  it "warns ahead when the balance will not cover it" do
    joined
    broke!
    live(start, Time.utc(2027, 2, 27))
    expect(emails).to eq(%w[subscription_started subscription_balance_low])
  end
end
