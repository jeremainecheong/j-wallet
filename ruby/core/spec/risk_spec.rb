# frozen_string_literal: true

# What a check does to real money: goes ahead, waits for a person, or stops.
RSpec.describe Risk, :db do
  around { |example| described_class.with_mode("enforce") { example.run } }
  after { described_class.flush }

  let(:shop) { new_merchant(fee_bps: 290) }
  let(:sender) { new_wallet(balance: 500_00) }
  let(:friend) { new_wallet }

  def answer(action, sign_in: false)
    reasons = [{ "rule" => "spec", "points" => 80, "text" => "Because the spec says so" }]
    allow(Risk::Judge).to receive(:call).and_return(Risk::Verdict.of(action, score: 80, reasons:, sign_in:))
  end

  def key = SecureRandom.uuid
  def assessments(**which) = described_class.flush && db[Sequel[:risk][:assessments]].where(which).all
  def reviews(subject) = db[Risk::Reviews::TABLE].where(subject:).order(:created_at).all
  def held(merchant_id = shop) = Funds.bucket_balance(db, merchant_id, :held, "USD")
  def pending(merchant_id = shop) = Funds.merchant_pending_balance(db, merchant_id, "USD")

  def decide(review, status)
    Jwallet::Shared::Db.transaction(db) { Risk::Reviews.decide!(db, review[:id], status:, by: "staff@spec", note: "") }
  end

  def send_money(amount: 100_00, key: self.key)
    Wallet.transfer(db, actor: "spec", key:, from_wallet_id: sender, to_wallet_id: friend, amount: usd(amount))
  end

  def pay(order_id, wallet_id: sender, key: self.key)
    Payments.pay_with_wallet(db, actor: "spec", key:, order_id:, wallet_id:)
  end

  def start_card(order_id, card: "pm_card_visa", **)
    Payments::CardPayments.start(db, actor: "spec", key:, order_id:, payment_method_id: card, **)
  end

  def report(attempt, status, **extra)
    intent = { "id" => "pi_#{attempt['attempt_id'].delete('-')[0, 24]}", "amount" => attempt["amount_minor"], "currency" => "usd",
               "status" => status, "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"] }, **extra }
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "api")
  end

  def decline(attempt) = report(attempt, "requires_payment_method", "last_payment_error" => { "code" => "card_declined" })
  def subject_of(from, to) = "transfer:#{owner_of(from)}:#{owner_of(to)}"

  describe "something that goes ahead" do
    it "is kept once, with what it became, however often the request is repeated" do
      same = key
      transfer = Array.new(3) { send_money(key: same) }.uniq
      expect(transfer.size).to eq(1)
      kept = assessments(buyer_id: owner_of(sender))
      expect(kept.size).to eq(1)
      expect(kept.first).to include(action: "ALLOW", degraded: false, enforced: true, amount: 100_00,
                                    reference_id: transfer.first["transfer_id"], counterparty_id: owner_of(friend))
    end

    it "is not counted when the money did not move" do
      expect { send_money(amount: 9_000_00) }.to raise_error(StandardError)
      expect(assessments(buyer_id: owner_of(sender))).to be_empty
    end
  end

  describe "a transfer somebody has to look at" do
    before { answer("HOLD") }

    it "does not move, opens one review, and counts further tries" do
      2.times { expect { send_money }.to raise_error(Risk::Refused) { expect(it.code).to eq("under_review") } }
      expect(balance_of(sender)).to eq(500_00)
      review = reviews(subject_of(sender, friend))
      expect(review.size).to eq(1)
      expect(review.first).to include(status: "OPEN", tries: 2, amount: 100_00, score: 80)
    end

    it "stays refused for the same request even after it is approved" do
      same = key
      expect { send_money(key: same) }.to raise_error(Risk::Refused)
      decide(reviews(subject_of(sender, friend)).first, "APPROVED")
      expect { send_money(key: same) }.to raise_error(Risk::Refused)
      expect(balance_of(friend)).to eq(0)
    end

    it "goes through once after staff approve it, for no more than they saw" do
      expect { send_money }.to raise_error(Risk::Refused)
      decide(reviews(subject_of(sender, friend)).first, "APPROVED")
      expect { send_money(amount: 100_01) }.to raise_error(Risk::Refused)
      results = race(4) { send_money }
      expect(results.count { it.is_a?(Hash) }).to eq(1)
      expect(balance_of(friend)).to eq(100_00)
    end

    it "stops a planned payment until staff approve it" do
      id = Schedules.create(db, actor: "spec", key:, wallet_id: sender, amount: usd(100_00), every: "MONTH", time_zone: "UTC",
                                first_on: Date.today.iso8601, note: "", to_wallet_id: friend)
      due = -> { db[Schedules::TABLE].where(id:).update(next_at: Sequel.lit("now() - INTERVAL '1 hour'"), retry_at: nil) }
      due.call
      expect([Schedules::Run.new(db).call(id), balance_of(friend)]).to eq([:retrying, 0])
      decide(reviews(subject_of(sender, friend)).first, "APPROVED")
      due.call
      expect([Schedules::Run.new(db).call(id), balance_of(friend)]).to eq([:done, 100_00])
    end

    it "opens one review when several requests arrive at once" do
      errors = race(6) { send_money }
      expect(errors.map(&:class).uniq).to eq([Risk::Refused])
      expect(reviews(subject_of(sender, friend)).map { it[:status] }).to eq(["OPEN"])
    end

    it "tells the truth when the review cannot be opened" do
      allow(Risk::Reviews).to receive(:pause).and_raise(Sequel::DatabaseError)
      expect { send_money }.to raise_error(Risk::Refused) { expect(it.code).to eq("check_unavailable") }
    end
  end

  it "refuses the same transfer for a month after staff said no" do
    answer("HOLD")
    expect { send_money }.to raise_error(Risk::Refused)
    decide(reviews(subject_of(sender, friend)).first, "DECLINED")
    RSpec::Mocks.space.proxy_for(Risk::Judge).reset
    expect { send_money(amount: 1_00) }.to raise_error(Risk::Refused) { expect(it.code).to eq("stopped_for_safety") }
  end

  describe "a payment somebody has to look at" do
    let(:order_id) { new_order(shop, 100_00) }

    before { answer("HOLD") }

    it "leaves what the shop earned before it ready to pay out, and clears like any other once it is fine" do
      described_class.with_mode("off") { pay(new_order(shop, 50_00)) }
      clear = -> { Funds.release_pending(db, merchant_id: shop, currency: "USD", as_of: Time.now + 5) }
      available = -> { Funds.bucket_balance(db, shop, :available, "USD") }
      clear.call
      earned = available.call
      expect(earned).to be_positive

      pay(order_id)
      expect([available.call, pending]).to eq([earned, 0])
      net = held
      expect(clear.call).to be_nil

      review = reviews("payment:#{order_id}").first
      Jwallet::Shared::Db.transaction(db) { Payments::KeptBack.give_back(db, review) }
      clear.call
      expect([available.call, held, pending]).to eq([earned + net, 0, 0])
    end

    it "from a balance goes through, and the shop's money is kept back until it is given back" do
      pay(order_id)
      review = reviews("payment:#{order_id}").first
      expect(review).to include(status: "OPEN", amount: 100_00, merchant_id: shop, buyer_id: owner_of(sender))
      net = 100_00 - db[Payments::TABLE].where(order_id:).get(:fee)
      expect([held, pending]).to eq([net, 0])

      Jwallet::Shared::Db.transaction(db) { Payments::KeptBack.give_back(db, review) }
      expect([held, pending]).to eq([0, net])
    end

    it "by card waits for the charge before there is anything to review" do
      attempt = start_card(order_id)
      expect(reviews("payment:#{order_id}").first[:status]).to eq("WAITING")
      report(attempt, "succeeded", "amount_received" => 100_00)
      expect(reviews("payment:#{order_id}").first).to include(status: "OPEN")
      expect([held, pending]).to eq([97_10, 0])
    end

    it "by card is forgotten when the card is declined, and the order can be paid again" do
      decline(start_card(order_id))
      expect(reviews("payment:#{order_id}").first[:status]).to eq("CLOSED")
      answer("ALLOW")
      report(start_card(order_id), "succeeded", "amount_received" => 100_00)
      expect([held, pending]).to eq([0, 97_10])
    end

    it "split between balance and card keeps back both parts" do
      buyer = owner_of(sender)
      Funding.register_settlements!
      FundingPlans.approve(db, actor: "spec", key:, order_id:, buyer_id: buyer, wallet_id: sender, wallet_amount: 40_00,
                               stripe_payment_method_id: "pm_card_visa", card_amount: 60_00)
      attempt = FundingPlans.execute(db, actor: "spec", key:, order_id:).fetch("payment_attempt")
      report(attempt, "succeeded", "amount_received" => 60_00)
      fees = db[Payments::TABLE].where(order_id:).sum(:fee)
      expect([held, pending]).to eq([100_00 - fees, 0])
      expect(reviews("payment:#{order_id}").first).to include(status: "OPEN", amount: 100_00)
    end

    it "ends by itself when the shop refunds it in full, and not before" do
      pay(order_id)
      Refunds.create_for_order(db, actor: "spec", key:, order_id:, amount: usd(30_00))
      expect(reviews("payment:#{order_id}").first[:status]).to eq("OPEN")
      Refunds.create_for_order(db, actor: "spec", key:, order_id:)
      expect(reviews("payment:#{order_id}").first).to include(status: "CLOSED", note: "Refunded in full")
      expect(held).to eq(0)
      expect(balance_of(sender)).to eq(500_00)
    end

    it "gives way to a dispute, so the money is kept back once and not twice" do
      report(start_card(order_id, buyer_id: owner_of(sender)), "succeeded", "amount_received" => 100_00)
      Disputes.apply_stripe_dispute(db, stripe_event_id: nil, dispute: {
                                      "id" => "dp_#{SecureRandom.hex(8)}", "object" => "dispute", "amount" => 100_00,
                                      "currency" => "usd",
                                      "payment_intent" => db[Payments::TABLE].where(order_id:).get(:stripe_payment_intent_id),
                                      "charge" => "ch_x", "reason" => "fraudulent", "status" => "needs_response",
                                      "created" => Time.now.to_i, "evidence_details" => {},
                                      "balance_transactions" => [{ "id" => "txn", "amount" => -100_00, "fee" => 15_00 }]
                                    })
      expect(reviews("payment:#{order_id}").first[:status]).to eq("CLOSED")
      expect(held).to eq(100_00)
      expect(assessments(order_id:).map { it[:outcome] }).to eq(["DISPUTED"])
    end
  end

  describe "a payment that is stopped" do
    it "leaves the order payable, says little, and keeps the reason for staff" do
      order_id = new_order(shop, 50_00)
      answer("BLOCK")
      expect { pay(order_id) }.to raise_error(Risk::Refused) { expect(it.code).to eq("payment_blocked") }
      expect(assessments(order_id:).first).to include(action: "BLOCK", score: 80)
      expect(reviews("payment:#{order_id}")).to be_empty
      answer("ALLOW")
      expect(pay(order_id)).to include("payment_id")
    end

    it "asks a guest to sign in when that would help" do
      answer("BLOCK", sign_in: true)
      expect { start_card(new_order(shop, 50_00)) }.to raise_error(Risk::Refused) { expect(it.code).to eq("sign_in_to_pay") }
    end
  end

  describe "joining a subscription" do
    let(:buyer) { new_buyer_with_wallet }
    let(:plan) do
      Subscriptions::Plans.create(db, actor: "spec", key:, merchant_id: shop, name: "Coffee pass", amount: 25_00,
                                      currency: "USD", period_unit: "MONTH")
    end

    def new_buyer_with_wallet
      id = SecureRandom.uuid
      db[BuyerAccounts::ACCOUNTS].insert(buyer_id: id, email: "#{id}@example.com")
      id.tap { new_wallet(balance: 100_00, owner_id: it) }
    end

    def join
      Subscriptions.join(db, actor: "spec", key:, plan_id: plan[:id], buyer_id: buyer, method: "WALLET", due_today: 25_00)
    end

    it "is checked like any payment" do
      join
      kept = { operation: "wallet_payment", merchant_id: shop, amount: 25_00, degraded: false }
      expect(assessments(buyer_id: buyer)).to contain_exactly(include(kept))
    end

    it "does not start when the first payment is refused" do
      answer("BLOCK")
      expect { join }.to raise_error(Risk::Refused)
      expect(db[Subscriptions::TABLE].where(buyer_id: buyer)).to be_empty
    end

    it "starts when the first payment is doubtful, with the shop's money kept back" do
      answer("HOLD")
      order_id = Subscriptions.charges(db, join["subscription_id"]).first[:order_id]
      expect(reviews("payment:#{order_id}")).to contain_exactly(include(status: "OPEN", merchant_id: shop))
      expect(held).to be_positive
    end
  end

  describe "with the real rules" do
    it "stops somebody trying card after card from one browser" do
      described_class.with_origin(Risk::Origin.new(address: key, device: key)) do
        4.times { |n| decline(start_card(new_order(shop, 1_00), card: "pm_#{n}")) && described_class.flush }
        expect { start_card(new_order(shop, 1_00), card: "pm_5") }.to raise_error(Risk::Refused) { expect(it.code).to eq("sign_in_to_pay") }
      end
    end

    describe "at a cafe's counter, with everybody on its Wi-Fi" do
      let(:wifi) { SecureRandom.uuid }

      def ring_up
        lines = [{ name: "Flat white", price: 5_00, quantity: 1 }]
        id = Till::Sales.create(db, actor: "spec", key:, merchant_id: shop, lines:, subtotal: 5_00)
        Till::Sales.find!(db, merchant_id: shop, id:)
      end

      def on_wifi(device: key, &) = described_class.with_origin(Risk::Origin.new(address: wifi, device:), &)
      def at_counter(sale) = Till::Sales.open_order(db, code: sale[:code], tip: 0, total: 5_00)[:id]

      def thief(tries, order: -> { new_order(shop, 1_00) })
        tries.times { |n| on_wifi { decline(start_card(order.call, card: "pm_#{n}")) } && described_class.flush }
      end

      it "takes the next customer's card after a thief used up the network" do
        thief(4)
        on_wifi { expect { start_card(new_order(shop, 5_00), card: "pm_new") }.to raise_error(Risk::Refused) }
        sale = ring_up
        on_wifi { expect(start_card(at_counter(sale), card: "pm_new")).to include("status" => "PENDING") }
        expect(assessments(sale_id: sale[:id])).to contain_exactly(include(action: "ALLOW", score: 0))
      end

      it "stops the one sale on which the cards are tried, and serves the next" do
        sale = ring_up
        thief(4, order: -> { at_counter(sale) })
        on_wifi { expect { start_card(at_counter(sale), card: "pm_5") }.to raise_error(Risk::Refused) }
        on_wifi { expect(start_card(at_counter(ring_up), card: "pm_new")).to include("status" => "PENDING") }
      end

      it "goes on selling after one phone's cards are declined" do
        phone = key
        4.times do |n|
          on_wifi(device: phone) { decline(start_card(new_order(shop, 1_00), card: "pm_#{n}")) }
          described_class.flush
        end
        on_wifi { expect(start_card(new_order(shop, 5_00), card: "pm_new")).to include("status" => "PENDING") }
      end
    end

    it "pauses a large transfer to a stranger from a browser never signed in from" do
      buyer = owner_of(sender)
      home = SecureRandom.uuid
      3.times { send_money(amount: 10_00) }
      db[Sequel[:risk][:devices]].insert(buyer_id: buyer, device_key: home, first_seen_at: Time.now - 9_000_000)
      described_class.flush
      thief = Risk::Origin.new(address: key, device: key)
      described_class.with_origin(thief) do
        expect { Wallet.transfer(db, actor: "spec", key:, from_wallet_id: sender, to_wallet_id: new_wallet, amount: usd(300_00)) }
          .to raise_error(Risk::Refused) { expect(it.code).to eq("under_review") }
      end
      described_class.with_origin(thief.with(device: home)) do
        expect(send_money(amount: 300_00)).to include("transfer_id")
      end
    end

    it "keeps to a shop's own limit for guests" do
      db[Sequel[:risk][:shop_settings]].insert(merchant_id: shop, guest_limit: 50_00)
      expect(start_card(new_order(shop, 50_00))).to include("status" => "PENDING")
      expect { start_card(new_order(shop, 50_01)) }.to raise_error(Risk::Refused) { expect(it.code).to eq("sign_in_to_pay") }
      own_server = { actor: "merchant:#{shop}", key:, payment_method_id: "pm" }
      expect(Payments::CardPayments.start(db, **own_server, order_id: new_order(shop, 80_00))).to include("status" => "PENDING")
    end
  end

  describe "when checks do not work" do
    before do
      allow(Risk::Store).to receive(:new).and_raise(Sequel::DatabaseDisconnectError)
      Risk::Assess.breaker = Risk::Breaker.new
    end

    after { Risk::Assess.breaker = nil }

    it "keeps shops selling: everyday payments go through, large ones are taken and looked at later" do
      small = new_order(shop, 80_00)
      expect(pay(small)).to include("payment_id")
      expect(assessments(order_id: small).first).to include(degraded: true, action: "ALLOW", amount: 80_00)
      large = new_order(shop, 700_00)
      expect(pay(large, wallet_id: new_wallet(balance: 700_00))).to include("payment_id")
      expect(reviews("payment:#{large}").first).to include(status: "OPEN")
    end

    it "lets small transfers go and asks for patience with large ones, without a review nobody could judge" do
      expect(send_money(amount: 200_00)).to include("transfer_id")
      expect { send_money(amount: 200_01) }.to raise_error(Risk::Refused) { expect(it.code).to eq("check_unavailable") }
      expect(reviews(subject_of(sender, friend))).to be_empty
    end

    it "does not wait for the same failure again and again" do
      20.times { described_class.check(operation: "top_up", actor: "spec", key:, amount: usd(1_00), to_wallet_id: sender) }
      expect(Risk::Store).to have_received(:new).exactly(5).times
    end
  end

  # Reading for many leaves out what these payments need not know. This fails when a rule starts to need it.
  describe "payments made together" do
    let(:random) { Random.new(1) }
    let(:browser) { SecureRandom.uuid }
    let(:asked) { Array.new(4) { { order_id: new_order(shop, 80_00), from_wallet_id: new_wallet(balance: 100_00) } } }
    let(:given) do
      { id: key, operation: "wallet_payment", card_key: nil, address_key: nil, device_key: browser, at: Time.now,
        through_api: false }
    end

    def any(*choices) = choices.sample(random:)

    # Something they did within ten minutes, an hour or three days.
    def earlier(buyer_id)
      at = Time.now - random.rand(any(600, 3_600, 86_400 * 3)) - 1
      Risk::Attempt.build(id: key, operation: any(*Risk::Windows::BY_OPERATION.keys), amount: random.rand(1..900_00), buyer_id:,
                          merchant_id: shop, counterparty_id: key, order_id: key, card_key: any(nil, key),
                          device_key: any(nil, browser), sale_id: key, at:)
                   .kept.merge(action: any("ALLOW", "HOLD", "BLOCK"), enforced: any(true, false), degraded: false, score: 1,
                               reasons: [], signals: {})
    end

    def signals(facts, rows) = Risk::Signals.from(facts.attempt, facts.picture.with(rows:))

    before do
      past = asked.flat_map { |ask| Array.new(60) { earlier(owner_of(ask[:from_wallet_id])) } }
      Risk::Writer.save(*past, db:)
      past.each { db[Risk::Writer::ASSESSMENTS].where(id: it[:id]).update(outcome: any(nil, "DECLINED", "DISPUTED")) }
    end

    it "are known as well as each would be alone" do
      together = Risk::StoreMany.new(db).about(asked.map { given.merge(it) }).map { signals(*it) }
      alone = asked.map do |ask|
        store = Risk::Store.new(db)
        facts = store.facts(given, ask)
        signals(facts, store.history(facts.attempt))
      end
      expect(together).to eq(alone)
      expect(alone.first).to include("people_on_device" => 4, "times_usual" => Float, "disputed_before" => be_positive)
    end
  end

  it "only watches in observe mode, and does nothing when off" do
    answer("BLOCK")
    described_class.with_mode("observe") { expect(send_money(amount: 1_00)).to include("transfer_id") }
    expect(assessments(buyer_id: owner_of(sender)).first).to include(action: "BLOCK", enforced: false)
    described_class.with_mode("off") { expect(send_money(amount: 1_00)).to include("transfer_id") }
    expect(assessments(buyer_id: owner_of(sender)).size).to eq(1)
  end

  it "acts on the answer in one block while everybody else is only watched" do
    answer("BLOCK")
    described_class.with_mode("observe") do
      described_class.enforcing { expect { send_money(amount: 1_00) }.to raise_error(Risk::Refused) }
      expect(Thread.new { described_class.mode }.value).to eq("observe")
      expect(send_money(amount: 1_00)).to include("transfer_id")
    end
  end

  it "gives up on a slow database within its own limit" do
    limit = Risk::Db.connection.fetch("SHOW statement_timeout").single_value
    expect(limit.to_i).to eq(Risk::Db::STATEMENT_TIMEOUT_MS)
    expect { Risk::Db.connection.get(Sequel.function(:pg_sleep, 2)) }.to raise_error(Sequel::DatabaseError, /timeout/)
  end

  it "notices a sign-in from another browser, but not the first one" do
    buyer = SecureRandom.uuid
    seen = ->(device) { described_class.signed_in(db, buyer_id: buyer, device:) }
    expect([seen["a"], seen["a"], seen["b"], seen["b"], seen[nil]]).to eq([false, false, true, false, false])
  end
end
