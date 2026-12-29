# frozen_string_literal: true

RSpec.describe Prepaid, :db do
  let!(:merchant) { new_merchant(fee_bps: 300) }
  let(:owner) { SecureRandom.uuid }
  let(:wallet) { new_wallet(balance: 100_000, owner_id: owner) }

  def tx(&) = Jwallet::Shared::Db.transaction(db, &)
  def key = SecureRandom.uuid

  def sell(paid: 5_000, value: paid, kind: "GIFT_CARD")
    tx { described_class.sell!(db, merchant_id: merchant, kind:, paid: usd(paid), value:, owner_id: owner, name: "Gift card") }
  end

  # Sells one paid from the balance and returns its row.
  def sold(**)
    order, credit = sell(**)
    pay(order[:id])
    now(credit)
  end

  def now(credit) = described_class.find!(db, credit[:id])
  def order(amount, *credits, shop: merchant) = new_order(shop, amount).tap { put(it, *credits) }
  def put(id, *credits) = tx { described_class.put!(db, order_id: id, credit_ids: credits.map { it[:id] }) }
  def pay(id, **) = Payments.pay_with_wallet(db, actor: "spec", key:, order_id: id, wallet_id: wallet, **)
  def pay_prepaid(id, key: self.key, **) = Payments.pay_with_prepaid(db, actor: "spec", key:, order_id: id, **)
  def refund(id, amount = nil) = Refunds.create_for_order(db, actor: "spec", key:, order_id: id, amount: amount && usd(amount))
  def pending = Funds.merchant_pending_balance(db, merchant, "USD")
  def owed = tx { Ledger.balance(db, described_class.account(db, merchant, "USD")) }
  def payments(id) = db[Payments::TABLE].where(order_id: id).order(:method).select_map(%i[method amount fee])

  def start_card(id, **) = Payments::CardPayments.start(db, actor: "spec", key:, order_id: id, payment_method_id: "pm_x", **)

  def finish_card(attempt, status, **more)
    intent = { "id" => "pi_#{attempt['attempt_id']}", "status" => status, "amount" => attempt["amount_minor"],
               "currency" => "usd", "amount_received" => attempt["amount_minor"], "latest_charge" => "ch_x",
               "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"] }, **more }
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "api")
  end

  def sold_by_card(**)
    order, credit = sell(**)
    [credit, finish_card(start_card(order[:id]), "succeeded"), order[:id]]
  end

  def dispute(attempt, status)
    withdrawn = [{ "id" => "txn_w", "amount" => -attempt["amount_minor"], "fee" => 1_500 }]
    object = { "id" => "dp_#{attempt['attempt_id']}", "object" => "dispute", "amount" => attempt["amount_minor"],
               "currency" => "usd", "charge" => "ch_x", "payment_intent" => attempt["payment_intent_id"],
               "reason" => "fraudulent", "status" => status,
               "created" => 1_796_550_000, "evidence_details" => { "due_by" => 1_797_400_000 },
               "balance_transactions" => withdrawn }
    Disputes.apply_stripe_dispute(db, dispute: object)
  end

  # Whatever happened: what the shop owes is what customers hold, and every journal balances.
  after do
    held = db[Prepaid::CREDITS].where(merchant_id: merchant).select_map(%i[balance held]).flatten.sum
    raise "the shop's prepaid account holds #{owed}, customers #{held}" unless owed == held

    accounts = db[Ledger::ACCOUNTS].where(owner_id: merchant).select(:id)
    sums = journal_sums(db[Ledger::POSTINGS].where(ledger_account_id: accounts).select(:journal_id))
    raise "a journal does not balance" unless sums.all?(&:zero?)
  end

  describe "selling" do
    it "owes the full value once paid, and takes the usual fee and the bonus from the shop" do
      credit = sold(paid: 5_000, value: 5_500)
      expect(credit).to include(status: "ACTIVE", balance: 5_500, held: 0)
      expect([owed, pending]).to eq([5_500, 5_000 - 150 - 5_500])
      usable = described_class.usable(db, merchant_id: merchant, owner_id: owner, currency: "USD")
      expect(usable.map { it[:id] }).to eq([credit[:id]])
    end

    it "is worth nothing until it is paid, and never when the card is declined" do
      order, credit = sell
      attempt = start_card(order[:id])
      finish_card(attempt, "requires_payment_method", "last_payment_error" => { "code" => "card_declined" })
      expect(now(credit)).to include(status: "WAITING", balance: 0)
      expect { put(new_order(merchant, 1_000), credit) }.to raise_error(described_class::InvalidRequest)
    end

    it "has an untaxed line, earns no reward and takes neither a reward, a code nor other prepaid money" do
      Rewards.set_program(db, merchant_id: merchant, actor: "spec",
                              terms: { kind: "CASHBACK", currency: "USD", percent_bps: 500, min_purchase: 0, expiry_months: 6 })
      credit = sold
      order, = sell(paid: 1_000)
      expect(Orders.lines(db, order[:id])).to match([include(kind: "GIFT_CARD", amount: 1_000, tax: 0)])
      expect(Rewards.for_order(db, order_id: order[:id], buyer_id: owner)).to be_nil
      expect(pay(order[:id])).not_to include("reward")
      other, = sell
      expect { put(other[:id], credit) }.to raise_error(described_class::InvalidRequest)
      expect { pay(other[:id], reward: 10) }.to raise_error(Rewards::InvalidRequest)
      expect { Discounts.apply(db, order_id: other[:id], code: "ANY") }.to raise_error(Discounts::Refused)
    end
  end

  describe "spending" do
    it "pays for a whole order without a second fee, once per key" do
      credit = sold(paid: 5_000)
      before = pending
      id = order(1_200, credit)
      once = pay_prepaid(id, key: "k-#{id}", expected: 1_200)
      expect(pay_prepaid(id, key: "k-#{id}", expected: 1_200)).to eq(once)
      expect(payments(id)).to eq([["PREPAID", 1_200, 0]])
      expect([now(credit)[:balance], owed, pending]).to eq([3_800, 3_800, before + 1_200])
      expect(Orders.find!(db, id)[:status]).to eq("COMPLETED")
    end

    it "covers part of an order, and the balance pays the rest and earns on it" do
      Rewards.set_program(db, merchant_id: merchant, actor: "spec",
                              terms: { kind: "CASHBACK", currency: "USD", percent_bps: 1_000, min_purchase: 0, expiry_months: 6 })
      credit = sold(paid: 1_000)
      id = order(3_000, credit)
      expect { pay(id, expected: 3_000) }.to raise_error(Orders::PriceChanged)
      expect(pay(id, expected: 2_000)["reward"]).to include("earned" => 200)
      expect(payments(id)).to eq([["PREPAID", 1_000, 0], ["WALLET", 2_000, 60]])
      expect(balance_of(wallet)).to eq(100_000 - 1_000 - 2_000)
    end

    it "uses several credits in the order given and leaves the rest on the last" do
      first, second = Array.new(2) { sold(paid: 1_000) }
      id = order(1_500, first, second)
      pay_prepaid(id)
      expect([first, second].map { now(it)[:balance] }).to eq([0, 500])
      expect(described_class.by_order(db, [id])[id].map { it[:amount] }).to eq([1_000, 500])
    end

    it "leaves a card enough to charge" do
      expect(Orders.find!(db, order(1_020, sold(paid: 1_000)))).to include(prepaid_amount: 970)
      expect(Orders.find!(db, order(40, sold(paid: 30)))).to include(prepaid_amount: 0)
    end

    it "is held while a card pays the rest, freed when it is declined, and spent when it goes through" do
      credit = sold(paid: 1_000)
      id = order(3_000, credit)
      attempt = start_card(id)
      expect(attempt["amount_minor"]).to eq(2_000)
      expect(now(credit)).to include(balance: 0, held: 1_000)
      finish_card(attempt, "requires_payment_method", "last_payment_error" => { "code" => "card_declined" })
      expect(now(credit)).to include(balance: 1_000, held: 0)
      finish_card(start_card(id), "succeeded")
      expect(now(credit)).to include(balance: 0, held: 0)
      expect(payments(id)).to eq([["CARD", 2_000, 60], ["PREPAID", 1_000, 0]])
    end

    it "splits what is left between balance and card" do
      id = order(3_000, sold(paid: 1_000))
      plan = { order_id: id, buyer_id: owner, wallet_id: wallet, stripe_payment_method_id: "pm_x" }
      expect { FundingPlans.approve(db, actor: "spec", key:, **plan, wallet_amount: 1_500, card_amount: 1_500) }
        .to raise_error(FundingPlans::InvalidRequest, /order is for 2000/)
      FundingPlans.approve(db, actor: "spec", key:, **plan, wallet_amount: 500, card_amount: 1_500)
      finish_card(FundingPlans.execute(db, actor: "spec", key:, order_id: id)["payment_attempt"], "succeeded")
      expect(payments(id).map { it.first(2) }).to eq([["CARD", 1_500], ["PREPAID", 1_000], ["WALLET", 500]])
    end

    it "cannot be spent twice by two orders at once" do
      credit = sold(paid: 1_000)
      ids = Array.new(4) { order(1_000, credit) }
      results = race(4) { pay_prepaid(ids[it]) }
      expect(results.grep(described_class::Gone).size).to eq(3)
      expect(now(credit)[:balance]).to eq(0)
    end

    it "is worked out again when a code changes the price, and can be taken off" do
      Discounts.create(db, actor: "spec", key:, merchant_id: merchant,
                           terms: { code: "HALF", kind: "PERCENT", currency: "USD", percent_bps: 5_000, min_spend: 0 })
      id = order(3_000, sold(paid: 2_000))
      Discounts.apply(db, order_id: id, code: "HALF")
      expect(Orders.find!(db, id)).to include(amount: 1_500, prepaid_amount: 1_500)
      Discounts.remove(db, order_id: id)
      expect(Orders.find!(db, id)).to include(amount: 3_000, prepaid_amount: 2_000)
      put(id)
      expect(Orders.find!(db, id)).to include(prepaid_amount: 0)
    end

    it "works only at the shop that sold it" do
      credit = sold
      expect { order(1_000, credit, shop: new_merchant) }.to raise_error(described_class::InvalidRequest)
    end
  end

  describe "refunding what was bought" do
    it "returns money first and prepaid money after it, last used first" do
      first, second = Array.new(2) { sold(paid: 1_000) }
      id = order(3_000, first, second)
      pay(id)
      refund(id, 1_500)
      expect([balance_of(wallet), now(second)[:balance]]).to eq([98_000, 500])
      refund(id)
      expect([now(first)[:balance], now(second)[:balance]]).to eq([1_000, 1_000])
      expect { refund(id, 1) }.to raise_error(Refunds::NotRefundable)
    end
  end

  describe "refunding the sale" do
    it "returns the unspent share of what was paid and takes the matching credit" do
      credit = sold(paid: 5_000, value: 5_500)
      visit = order(1_100, credit)
      pay_prepaid(visit)
      expect { refund(credit[:order_id], 4_001) }.to raise_error(Refunds::NotRefundable, /4000 remaining/)
      refund(credit[:order_id], 1_000)
      expect(now(credit)[:balance]).to eq(3_300)
      refund(credit[:order_id])
      expect([now(credit)[:balance], owed, balance_of(wallet)]).to eq([0, 0, 99_000])
      expect { refund(credit[:order_id]) }.to raise_error(Refunds::NotRefundable, /has been spent/)

      refund(visit)
      expect(now(credit)[:balance]).to eq(1_100)
      refund(credit[:order_id])
      expect([owed, balance_of(wallet)]).to eq([0, 100_000])
    end

    it "puts the credit back when the card refund does not go through" do
      credit, _, id = sold_by_card(paid: 5_000, value: 5_500)
      refunded = refund(id).first
      expect(now(credit)[:balance]).to eq(0)
      Refunds.fail_card_refund(db, refund_id: refunded["id"], failure_reason: "closed account")
      expect(now(credit)[:balance]).to eq(5_500)
    end
  end

  describe "a disputed sale" do
    it "stops spending while it is open and starts again when the shop wins" do
      credit, attempt = sold_by_card
      dispute(attempt, "needs_response")
      expect(now(credit)[:status]).to eq("FROZEN")
      expect { order(1_000, credit) }.to raise_error(described_class::InvalidRequest)
      dispute(attempt, "won")
      expect(now(credit)).to include(status: "ACTIVE", balance: 5_000)
    end

    it "cancels what is left when the shop loses, also what comes back later" do
      credit, attempt = sold_by_card
      visit = order(1_000, credit)
      pay_prepaid(visit)
      dispute(attempt, "lost")
      expect(now(credit)).to include(status: "CANCELLED", balance: 0)
      refund(visit)
      expect([now(credit)[:balance], owed]).to eq([0, 0])
    end
  end

  describe "a sale held for a fraud check" do
    around { |example| Risk.with_mode("enforce") { example.run } }

    before do
      reasons = [{ "rule" => "spec", "points" => 80, "text" => "Because the spec says so" }]
      allow(Risk::Judge).to receive(:call).and_return(Risk::Verdict.of("HOLD", score: 80, reasons:, sign_in: false))
    end

    def review(id) = db[Risk::Reviews::TABLE].where(subject: "payment:#{id}").first

    it "cannot be spent until it turns out fine" do
      credit, _attempt, id = sold_by_card
      expect(now(credit)[:status]).to eq("FROZEN")
      tx { Payments::KeptBack.give_back(db, review(id)) }
      expect(now(credit)).to include(status: "ACTIVE", balance: 5_000)
    end

    it "is gone when the payment is refunded instead" do
      credit, _attempt, id = sold_by_card
      refund(id)
      expect(now(credit)).to include(balance: 0)
      expect([owed, review(id)[:status]]).to eq([0, "CLOSED"])
    end
  end
end
