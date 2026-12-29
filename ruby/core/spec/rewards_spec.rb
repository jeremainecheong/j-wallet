# frozen_string_literal: true

RSpec.describe Rewards, :db do
  let(:merchant) { new_merchant(fee_bps: 300) }
  let(:owner) { SecureRandom.uuid }
  let(:buyer) { new_wallet(balance: 100_000, owner_id: owner) }

  def coffee_card(**changes)
    set(kind: "STAMPS", currency: "USD", every: 4, reward_amount: 500, min_purchase: 300, expiry_months: 6, **changes)
  end

  def cashback(**changes)
    set(kind: "CASHBACK", currency: "USD", percent_bps: 500, min_purchase: 0, expiry_months: 6, **changes)
  end

  def set(**terms) = described_class.set_program(db, merchant_id: merchant, actor: "spec", terms:)

  def pay(amount, reward: 0, wallet: buyer, key: SecureRandom.uuid, order: new_order(merchant, amount))
    Payments.pay_with_wallet(db, actor: "spec", key:, order_id: order, wallet_id: wallet, reward:)
  end

  def refund(paid, amount = nil)
    Refunds.create(db, actor: "spec", key: SecureRandom.uuid, payment_id: paid["payment_id"], amount: amount && usd(amount))
  end

  def member = db[Rewards::MEMBERS].where(merchant_id: merchant, buyer_id: owner).first
  def aside = Jwallet::Shared::Db.transaction(db) { Ledger.balance(db, described_class.account(db, merchant, "USD")) }
  def pending = Funds.merchant_pending_balance(db, merchant, "USD")

  # Whatever happened: the money set aside is what buyers hold, each member's
  # credit follows from their visits, and every journal balances.
  after do
    members = db[Rewards::MEMBERS].where(merchant_id: merchant).all
    next if members.empty?

    raise "money set aside does not match credit" unless aside == members.sum { [it[:credit], 0].max }
    raise "credit does not follow from visits" unless members.all? { it[:credit] == credit_from_visits(it) }

    accounts = db[Ledger::ACCOUNTS].where(owner_id: merchant).select(:id)
    sums = journal_sums(db[Ledger::POSTINGS].where(ledger_account_id: accounts).select(:journal_id))
    raise "a journal does not balance" unless sums.all?(&:zero?)
  end

  def credit_from_visits(member)
    visits = db[Rewards::VISITS].where(member_id: member[:id]).all
    visits.sum { it[:earned] - it[:taken_back] - it[:used] + it[:restored] } - member[:expired]
  end

  describe "a stamp card" do
    before { coffee_card }

    it "makes every fourth visit free, sets the money aside when it is earned and charges no fee on it" do
      outcomes = Array.new(3) { pay(450)["reward"] }
      expect(outcomes.map { it.values_at("stamps_earned", "stamps", "earned", "credit") })
        .to eq([[1, 1, 0, 0], [1, 2, 0, 0], [1, 0, 500, 500]])
      expect(aside).to eq(500)
      before = [balance_of(buyer), pending]

      free = pay(450, reward: 450)

      expect(free).to include("fee_minor" => 0, "reward" => include("used" => 450, "stamps_earned" => 0, "stamps" => 0,
                                                                    "earned" => 0, "credit" => 50))
      expect([balance_of(buyer), pending]).to eq([before.first, before.last + 450])
      expect(db[Payments::TABLE].where(id: free["payment_id"]).first).to include(amount: 450, reward_amount: 450, fee: 0)
    end

    it "gives no stamp below the smallest purchase, counted on what came from the balance" do
      expect(pay(299)["reward"]).to include("stamps_earned" => 0)
      3.times { pay(300) }
      expect(pay(700, reward: 500)["reward"]).to include("stamps_earned" => 0, "credit" => 0)
      expect(pay(300)["reward"]).to include("stamps_earned" => 1)
    end

    it "takes the stamp back when the purchase is refunded, but not for a part that leaves enough" do
      paid = pay(1_000)
      refund(paid, 700)
      expect(member[:stamps]).to eq(1)
      refund(paid, 1)
      expect(member[:stamps]).to eq(0)
      refund(paid)
      expect(member).to include(stamps: 0, credit: 0)
    end

    it "takes back an unspent reward when a visit that filled the card is refunded" do
      visits = Array.new(3) { pay(450) }
      refund(visits.first)
      expect(member).to include(stamps: 2, credit: 0)
      expect(aside).to eq(0)
      expect(pay(450)["reward"]).to include("earned" => 500, "credit" => 500)
    end

    it "lets later rewards make up a reward that was spent before the refund, and never cuts the refund" do
      visits = Array.new(3) { pay(450) }
      pay(450, reward: 450)
      before = balance_of(buyer)
      visits.each { refund(it) }
      expect(balance_of(buyer)).to eq(before + 1_350)
      expect(member).to include(stamps: 0, credit: -450)
      expect(Array.new(3) { pay(450)["reward"]["credit"] }).to eq([0, 0, 50])
    end
  end

  describe "money back" do
    before { cashback }

    it "earns a share of what was paid, rounded down, so splitting an order gains nothing" do
      expect(pay(459)["reward"]).to include("earned" => 22, "credit" => 22)
      expect(Array.new(3) { pay(19)["reward"]["earned"] }).to eq([0, 0, 0])
      expect(aside).to eq(22)
    end

    it "pays part of an order, and earns only on the rest" do
      pay(10_000)
      before = balance_of(buyer)
      outcome = pay(1_000, reward: 500)
      expect(outcome).to include("fee_minor" => 15, "reward" => include("used" => 500, "earned" => 25, "credit" => 25))
      expect(balance_of(buyer)).to eq(before - 500)
    end

    it "takes back exactly what the refunded part earned, in any number of refunds" do
      paid = pay(1_000)
      [333, 333, 334].each { refund(paid, it) }
      expect(member[:credit]).to eq(0)
    end

    it "returns money first and the reward last, never the reward as money" do
      pay(10_000)
      paid = pay(1_000, reward: 400)
      before = balance_of(buyer)

      expect(refund(paid, 700)).to include("amount_minor" => 700, "reward_minor" => 100)
      expect(refund(paid)).to include("amount_minor" => 300, "reward_minor" => 300)

      expect(balance_of(buyer)).to eq(before + 600)
      expect(member[:credit]).to eq(500)
      expect { refund(paid) }.to raise_error(Refunds::NotRefundable)
    end

    it "refuses more credit than the buyer has, or than the order is worth, and leaves the order payable" do
      pay(1_000)
      order = new_order(merchant, 40)
      expect { pay(40, order:, reward: 51) }.to raise_error(Rewards::InvalidRequest)
      expect { pay(1_000, reward: 51) }.to raise_error(Rewards::Changed)
      expect { pay(1_000, reward: -1) }.to raise_error(Rewards::InvalidRequest)
      expect(pay(40, order:, reward: 40)["reward"]).to include("credit" => 10)
    end

    it "uses a reward once when two payments race for it, and replays a retry" do
      pay(10_000)
      orders = Array.new(4) { new_order(merchant, 500) }
      results = race(4) { pay(500, order: orders[it], reward: 500) }
      expect(results.grep(Rewards::Changed).size).to eq(3)

      order = new_order(merchant, 200)
      key = SecureRandom.uuid
      first = pay(200, order:, key:)
      expect(pay(200, order:, key:)).to eq(first)
      expect(member[:visits]).to eq(3)
    end

    it "survives payments and refunds of one buyer at the same moment" do
      visits = Array.new(4) { pay(1_000) }
      orders = Array.new(4) { new_order(merchant, 1_000) }
      results = race(8) { it < 4 ? refund(visits[it]) : pay(1_000, order: orders[it - 4]) }
      expect(results.grep(StandardError)).to be_empty
      expect(member[:credit]).to eq(200)
    end

    it "keeps each shop's credit at that shop" do
      pay(10_000)
      other = new_merchant
      terms = { kind: "CASHBACK", currency: "USD", percent_bps: 100, min_purchase: 0, expiry_months: 1 }
      described_class.set_program(db, merchant_id: other, actor: "spec", terms:)
      expect { pay(500, order: new_order(other, 500), reward: 100) }.to raise_error(Rewards::Changed)
    end
  end

  describe "ending" do
    it "expires stamps and credit after the last visit and gives the money back to the shop" do
      cashback
      paid = pay(1_000)
      before = pending
      db[Rewards::MEMBERS].where(id: member[:id]).update(expires_at: Sequel.lit("now() - '1 minute'::INTERVAL"))
      described_class.expire(db, limit: 1000)
      expect(member).to include(credit: 0, expired: 50)
      expect(pending).to eq(before + 50)

      refund(paid)
      expect(member[:credit]).to eq(0)
    end

    it "keeps what buyers have when the shop stops, and earns nothing more" do
      cashback
      pay(1_000)
      described_class.end_program(db, merchant_id: merchant)
      expect(described_class.standings(db, owner)).to contain_exactly(include("credit" => 50, "program" => nil))
      expect(pay(1_000)).not_to have_key("reward")
      expect(pay(1_000, reward: 50)["reward"]).to include("used" => 50, "earned" => 0, "credit" => 0)
      expect(described_class.standings(db, owner)).to be_empty
    end

    it "carries credit over to new terms, and refunds old visits on the old ones" do
      cashback
      paid = pay(1_000)
      coffee_card
      expect(pay(1_000)["reward"]).to include("stamps" => 1, "credit" => 50)
      refund(paid)
      expect(member).to include(stamps: 1, credit: 0)
    end
  end

  describe "terms" do
    it "writes a new program only when something changed" do
      first = coffee_card
      expect(coffee_card[:id]).to eq(first[:id])
      second = coffee_card(every: 10)
      expect(described_class.program(db, merchant)[:id]).to eq(second[:id])
      expect(db[Rewards::PROGRAMS].where(merchant_id: merchant, ended_at: nil).count).to eq(1)
    end

    it "refuses terms that would cost the shop more than customers spend, and nonsense" do
      expect { coffee_card(reward_amount: 901) }.to raise_error(Rewards::InvalidRequest, /worth more/)
      expect { coffee_card(every: 2) }.to raise_error(Rewards::InvalidRequest, /every/)
      expect { cashback(percent_bps: 2001) }.to raise_error(Rewards::InvalidRequest, /percent/)
      expect { cashback(expiry_months: 0) }.to raise_error(Rewards::InvalidRequest, /expiry/)
      expect { set(kind: "POINTS") }.to raise_error(Rewards::InvalidRequest, /kind/)
    end
  end

  it "shows a buyer what an order offers before and after they sign in" do
    order_id = new_order(merchant, 300)
    expect(described_class.for_order(db, order_id:)).to be_nil
    cashback
    expect(described_class.for_order(db, order_id:)).to include("credit" => 0, "usable" => 0)
    pay(10_000)
    expect(described_class.for_order(db, order_id:, buyer_id: owner)).to include("credit" => 500, "usable" => 300)
    expect(described_class.for_order(db, order_id: new_order(merchant, 300, intent: "AUTHORIZE"), buyer_id: owner))
      .to include("usable" => 0)
  end

  it "never carries out a payment it refused because the reward had changed, even once the reward is there" do
    cashback
    order = new_order(merchant, 1_000)
    key = SecureRandom.uuid
    expect { pay(1_000, reward: 50, key:, order:) }.to raise_error(Rewards::Changed)
    pay(1_000)
    expect { pay(1_000, reward: 50, key:, order:) }.to raise_error(Rewards::Changed)
    expect(pay(1_000, reward: 50, order:)["reward"]).to include("used" => 50)
  end

  it "says what paying an order earned, and where that leaves the buyer" do
    order = -> { new_order(merchant, 450) }
    plain = order.call
    pay(450, order: plain)
    expect(described_class.earned(db, order_id: plain)).to be_nil
    coffee_card
    orders = Array.new(3) { order.call.tap { |id| pay(450, order: id) } }
    expect(described_class.earned(db, order_id: orders.first))
      .to eq("kind" => "STAMPS", "stamps_earned" => 1, "earned" => 0, "stamps" => 0, "credit" => 500, "ready" => true,
             "used" => 0)
    expect(described_class.earned(db, order_id: orders.last)).to include("earned" => 500)
    expect(described_class.earned(db, order_id: order.call)).to be_nil
  end

  it "says the same of a payment link, before there is an order" do
    link = lambda do |**price|
      id = PaymentLinks.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, title: "Bread", currency: "USD",
                                   **price)
      PaymentLinks.find!(db, merchant_id: merchant, id:)[:code]
    end
    cashback
    pay(10_000)
    expect(described_class.for_link(db, code: link.call(pricing: "FIXED", amount: 300), buyer_id: owner))
      .to include("credit" => 500, "usable" => 300)
    expect(described_class.for_link(db, code: link.call(pricing: "OPEN", minimum: 100),
                                        buyer_id: owner)).to include("usable" => 500)
    expect(described_class.for_link(db, code: link.call(pricing: "OPEN", minimum: 100))).to include("credit" => 0, "usable" => 0)
  end

  it "adds up what rewards cost against sales to people who came back" do
    cashback
    db[Merchants::TABLE].where(id: merchant).update(wallet_fee_bps: 100)
    pay(10_000)
    pay(2_000, reward: 500)
    refund(pay(1_000))
    results = described_class.results(db, merchant)
    expect(results).to include(members: 1, returning_members: 1, visits: 3, sales: 11_500, repeat_sales: 1_500, cost: 500,
                               fees_saved: 250, outstanding: 75)
    expect(results[:weeks].size).to eq(12)
    expect(results[:weeks].last).to include(repeat_sales: 1_500, cost: 500)
  end

  it "lists a purchase a reward paid for in the wallet's activity" do
    cashback
    pay(11_000)
    pay(500, reward: 500)
    pay(600, reward: 25)
    page = Wallet.activity(db, wallet_id: buyer, limit: 2)
    expect(page.entries.map { [it.kind, it.amount.amount_minor, it.reward_minor, it.merchant_name] })
      .to eq([[:order_payment, -575, 25, "Spec Shop"], [:order_payment, 0, 500, "Spec Shop"]])
    older = Wallet.activity(db, wallet_id: buyer, limit: 2, cursor: page.next_cursor).entries
    expect(older.first.amount.amount_minor).to eq(-11_000)
  end
end
