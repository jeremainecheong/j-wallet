# frozen_string_literal: true

# Rewards on orders paid by card, in part or in full, with and without an account.
RSpec.describe Rewards, :db do
  let(:merchant) { new_merchant(fee_bps: 300) }
  let(:buyer) { SecureRandom.uuid }

  def cashback(percent_bps: 1_000, min_purchase: 0)
    set(kind: "CASHBACK", currency: "USD", percent_bps:, min_purchase:, expiry_months: 6)
  end

  def coffee_card = set(kind: "STAMPS", currency: "USD", every: 3, reward_amount: 500, min_purchase: 300, expiry_months: 6)
  def set(**terms) = described_class.set_program(db, merchant_id: merchant, actor: "spec", terms:)

  def start(order_id, buyer_id: buyer, reward: 0, key: SecureRandom.uuid)
    Payments::CardPayments.start(db, actor: "spec", key:, order_id:, payment_method_id: "pm_card_visa", buyer_id:, reward:)
  end

  def answer(attempt, status, **extra)
    intent = { "id" => "pi_#{attempt['attempt_id']}", "status" => status, "amount" => attempt["amount_minor"], "currency" => "usd",
               "amount_received" => status == "succeeded" ? attempt["amount_minor"] : 0,
               "latest_charge" => "ch_#{attempt['attempt_id']}" }
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], source: "api",
                                                    payment_intent: intent.merge(extra.transform_keys(&:to_s)))
  end

  def decline(attempt) = answer(attempt, "requires_payment_method", last_payment_error: { "code" => "card_declined" })

  # Returns the order's id.
  def pay(amount, **)
    new_order(merchant, amount).tap { |id| answer(start(id, **), "succeeded") }
  end

  def refund(order_id, amount = nil)
    Refunds.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id:, amount: amount && usd(amount))
  end

  def bounce(refund) = Refunds.fail_card_refund(db, refund_id: refund["id"], failure_reason: "spec")

  def dispute(order_id, status, amount: nil)
    payment = payments(order_id).find { it[:method] == "CARD" }
    amount ||= payment[:amount]
    object = { "id" => "dp_#{payment[:id]}", "object" => "dispute", "amount" => amount, "currency" => "usd", "charge" => payment[:stripe_charge_id],
               "payment_intent" => payment[:stripe_payment_intent_id], "reason" => "fraudulent", "status" => status,
               "created" => Time.now.to_i, "evidence_details" => { "due_by" => Time.now.to_i + 86_400 },
               "balance_transactions" => [{ "id" => "txn", "amount" => -amount, "fee" => 1_500 }] }
    object["balance_transactions"] << { "id" => "back", "amount" => amount, "fee" => 0 } if status == "won"
    Disputes.apply_stripe_dispute(db, dispute: object, stripe_event_id: "evt_#{SecureRandom.hex(6)}")
  end

  def payments(order_id) = db[Payments::TABLE].where(order_id:).order(:method).all
  def member(buyer_id = buyer) = db[Rewards::MEMBERS].where(merchant_id: merchant, buyer_id:).first
  def aside = Jwallet::Shared::Db.transaction(db) { Ledger.balance(db, described_class.account(db, merchant, "USD")) }
  def pending = Funds.merchant_pending_balance(db, merchant, "USD")
  def fresh_email = "#{SecureRandom.hex(8)}@example.com"

  def sign_in(email)
    code = BuyerAccounts.start_sign_in(db, email:)
    BuyerAccounts.verify_sign_in(db, sign_in_id: code["sign_in_id"], code: code["code"]).dig("account", "buyer_id")
  end

  # Whatever happened: the money set aside is what buyers hold or are paying
  # with, each member's credit follows from their visits, and every journal balances.
  after do
    members = db[Rewards::MEMBERS].where(merchant_id: merchant).all
    raise "money set aside does not match credit" unless aside == members.sum { [it[:credit], 0].max + it[:held] }

    members.each do |row|
      visits = db[Rewards::VISITS].where(member_id: row[:id]).all
      earned = visits.sum { it[:earned] - it[:taken_back] - it[:used] + it[:restored] } - row[:expired] - row[:held]
      raise "credit #{row[:credit]} does not follow from visits, which leave #{earned}" unless row[:credit] == earned
    end
    accounts = db[Ledger::ACCOUNTS].where(owner_id: merchant).select(:id)
    sums = journal_sums(db[Ledger::POSTINGS].where(ledger_account_id: accounts).select(:journal_id))
    raise "a journal does not balance" unless sums.all?(&:zero?)
  end

  it "earns on a card payment, once however often Stripe reports it" do
    cashback
    order = new_order(merchant, 2_000)
    attempt = start(order)
    3.times { answer(attempt, "succeeded") }

    expect(member).to include(credit: 200, visits: 1)
    expect(pending).to eq(2_000 - 60 - 200)
    expect(described_class.earned_by(db, order_id: order, buyer_id: buyer))
      .to include("earned" => 200, "credit" => 200, "used" => 0, "merchant_name" => "Spec Shop")
    expect(described_class.earned_by(db, order_id: order, buyer_id: SecureRandom.uuid)).to be_nil
  end

  it "earns when a merchant captures an authorized card later" do
    cashback
    order = new_order(merchant, 2_000, intent: "AUTHORIZE")
    attempt = start(order)
    answer(attempt, "requires_capture", amount_capturable: 2_000)
    expect(member).to be_nil
    answer(attempt, "succeeded")
    expect(member[:credit]).to eq(200)
  end

  it "stamps one card whether a visit is paid from the balance or by card" do
    coffee_card
    pay(450)
    wallet = new_wallet(balance: 10_000, owner_id: buyer)
    outcome = Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(merchant, 450), wallet_id: wallet)
    expect(outcome["reward"]).to include("earned" => 500, "stamps" => 0, "credit" => 500)
  end

  it "earns once on a whole split order, and gives nothing back while enough of it is kept" do
    cashback(min_purchase: 3_000)
    wallet = new_wallet(balance: 1_000, owner_id: buyer)
    order_id = new_order(merchant, 4_000)
    plan = { order_id:, buyer_id: buyer, wallet_id: wallet, wallet_amount: 1_000, stripe_payment_method_id: "pm_card_visa", card_amount: 3_000 }
    FundingPlans.approve(db, actor: "spec", key: SecureRandom.uuid, **plan)
    attempt = FundingPlans.execute(db, actor: "spec", key: SecureRandom.uuid, order_id:)["payment_attempt"]
    answer(attempt, "succeeded")
    expect(member).to include(credit: 400, visits: 1)

    refund(order_id, 1_000)
    expect(member[:credit]).to eq(300)
    refund(order_id, 2_500)
    expect(member[:credit]).to eq(0)
  end

  describe "using a reward with a card" do
    before do
      cashback
      pay(10_000)
    end

    it "charges the card the rest, and books the reward's part as a payment of its own without a fee" do
      before = pending
      order = new_order(merchant, 3_000)
      attempt = start(order, reward: 1_000)
      expect(attempt).to include("amount_minor" => 2_000, "reward_minor" => 1_000)
      expect(member).to include(credit: 0, held: 1_000)
      expect(described_class.for_order(db, order_id: new_order(merchant, 500), buyer_id: buyer)).to include("usable" => 0)

      answer(attempt, "succeeded")

      expect(payments(order).map { it.slice(:method, :amount, :reward_amount, :fee) })
        .to eq([{ method: "CARD", amount: 2_000, reward_amount: 0, fee: 60 }, { method: "REWARD", amount: 1_000, reward_amount: 1_000, fee: 0 }])
      expect(member).to include(credit: 200, held: 0)
      expect(pending - before).to eq(3_000 - 60 - 200)
      expect(described_class.earned_by(db, order_id: order, buyer_id: buyer)).to include("used" => 1_000, "earned" => 200)
      expect(Payments.taken_and_refunded(db, [order])[order]).to eq(payment_id: payments(order).first[:id], refunded_minor: 0)
      expect(Payments.methods_by_order(db, [order])[order]).to eq(%w[CARD])
    end

    it "gives the reward back when the card is declined, and it can be used again" do
      order = new_order(merchant, 3_000)
      decline(start(order, reward: 1_000))
      expect(member).to include(credit: 1_000, held: 0)
      answer(start(order, reward: 1_000), "succeeded")
      expect(member).to include(credit: 200, held: 0)
    end

    it "lets one payment have it when a card and a balance want it at once" do
      wallet = new_wallet(balance: 10_000, owner_id: buyer)
      orders = Array.new(4) { new_order(merchant, 2_000) }
      results = race(4) do |i|
        next start(orders[i], reward: 1_000) if i.even?

        Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: orders[i], wallet_id: wallet, reward: 1_000)
      end
      expect(results.grep(Rewards::Changed).size).to eq(3)
      expect(results.grep(StandardError).size).to eq(3)
    end

    it "refuses what makes no sense and leaves the order payable" do
      order = new_order(merchant, 1_030)
      expect { start(order, reward: 1_000) }.to raise_error(Orders::NotPayable, /at least 50/)
      expect { start(order, reward: -5) }.to raise_error(Rewards::InvalidRequest)
      expect { start(order, reward: 500, buyer_id: nil) }.to raise_error(Rewards::InvalidRequest)
      expect { start(new_order(merchant, 9_000), reward: 1_001) }.to raise_error(Rewards::Changed)
      expect { start(new_order(merchant, 5_000, intent: "AUTHORIZE"), reward: 100) }.to raise_error(Rewards::InvalidRequest)
      expect(start(order, reward: 980)).to include("amount_minor" => 50)
    end

    it "keeps what a refund took below zero when the reward comes back" do
      first = db[Orders::TABLE].where(merchant_id: merchant).get(:id)
      attempt = start(new_order(merchant, 3_000), reward: 1_000)
      refund(first)
      expect(member).to include(credit: -1_000, held: 1_000)
      decline(attempt)
      expect(member).to include(credit: 0, held: 0)
      expect(aside).to eq(0)
    end

    it "refunds the card first and the reward last, which never becomes money" do
      order = pay(3_000, reward: 1_000)
      expect(refund(order, 2_500).map { it.values_at("amount_minor", "reward_minor", "status") })
        .to eq([[2_000, 0, "PENDING"], [500, 500, "SUCCEEDED"]])
      expect(member[:credit]).to eq(500)
      refund(order)
      expect(member[:credit]).to eq(1_000)
    end
  end

  describe "money that goes back" do
    it "takes back what a refund undoes, and gives it again when the refund bounces" do
      cashback
      order = pay(2_000)
      partial = refund(order, 500).first
      expect(member[:credit]).to eq(150)
      whole = refund(order).first
      expect(member[:credit]).to eq(0)
      Refunds.complete_card_refund(db, refund_id: whole["id"], stripe_refund_id: "re_#{SecureRandom.hex(6)}")
      bounce(whole)
      expect(member[:credit]).to eq(150)
      bounce(partial)
      expect(member[:credit]).to eq(200)
    end

    it "gives a stamp again, and the full card it had filled" do
      coffee_card
      first = pay(450)
      pay(450)
      expect(member).to include(stamps: 0, credit: 500)
      back = refund(first).first
      expect(member).to include(stamps: 1, credit: 0)
      bounce(back)
      expect(member).to include(stamps: 0, credit: 500)
    end

    it "takes the reward off a disputed payment, and gives it again only if the shop wins" do
      cashback
      won = pay(2_000)
      lost = pay(3_000)
      dispute(won, "needs_response")
      dispute(lost, "needs_response")
      expect(member[:credit]).to eq(0)
      dispute(won, "won")
      dispute(lost, "lost")
      expect(member[:credit]).to eq(200)
      expect(described_class.results(db, merchant)).to include(sales: 2_000, visits: 2)
    end

    it "leaves someone who spent a disputed reward owing it" do
      cashback
      order = pay(10_000)
      pay(2_000, reward: 1_000)
      dispute(order, "needs_response")
      expect(member[:credit]).to eq(100 - 1_000)
      expect(aside).to eq(0)
    end
  end

  describe "paying without an account" do
    it "sets nothing aside until somebody claims it, once" do
      cashback
      order = pay(2_000, buyer_id: nil)
      expect(aside).to eq(0)
      expect(described_class.earned_by(db, order_id: order, buyer_id: nil))
        .to include("earned" => 200, "stamps_earned" => 0, "merchant_name" => "Spec Shop")

      expect(described_class.claim(db, order_id: order, buyer_id: buyer)).to include("earned" => 200, "credit" => 200)
      expect(described_class.claim(db, order_id: order, buyer_id: buyer)).to include("credit" => 200)
      expect(member).to include(credit: 200, visits: 1)
      expect { described_class.claim(db, order_id: order, buyer_id: SecureRandom.uuid) }.to raise_error(Rewards::NotClaimable)
      expect(described_class.earned_by(db, order_id: order, buyer_id: nil)).to be_nil
      refund(order)
      expect(member[:credit]).to eq(0)
    end

    it "gives one claim to one of two people who try at once" do
      coffee_card
      order = pay(450, buyer_id: nil)
      results = race(4) { described_class.claim(db, order_id: order, buyer_id: SecureRandom.uuid) }
      expect(results.grep(Rewards::NotClaimable).size).to eq(3)
    end

    it "claims only what is left after a refund, and nothing once it is all gone or disputed" do
      cashback
      part = pay(2_000, buyer_id: nil)
      refund(part, 500)
      expect(described_class.claim(db, order_id: part, buyer_id: buyer)).to include("earned" => 150)
      refund(part, 1_000)
      expect(member[:credit]).to eq(50)

      gone = pay(2_000, buyer_id: nil)
      dispute(gone, "needs_response")
      expect(described_class.unclaimed(db, order_id: gone)).to be_nil
      dispute(gone, "won")
      expect(described_class.unclaimed(db, order_id: gone)).to include("earned" => 200)
    end

    it "keeps it for an address until someone signs in with it" do
      coffee_card
      email = fresh_email
      orders = Array.new(2) { pay(450, buyer_id: nil) }
      described_class.keep_for(db, order_id: orders.first, email: fresh_email)
      orders.each { described_class.keep_for(db, order_id: it, email: " #{email.upcase}") }
      expect(aside).to eq(0)

      owner = sign_in(email)
      expect(described_class.claim_kept(db, buyer_id: owner, email:)).to eq(2)
      expect(described_class.claim_kept(db, buyer_id: owner, email:)).to eq(0)
      expect(member(owner)).to include(credit: 500, stamps: 0, visits: 2)
      expect(db[Rewards::VISITS].where(merchant_id: merchant).exclude(claim_email: nil).count).to eq(0)
    end

    it "gives it at once to an address that has an account, and says nothing about that" do
      cashback
      email = fresh_email
      owner = sign_in(email)
      order = pay(2_000, buyer_id: nil)
      2.times { expect(described_class.keep_for(db, order_id: order, email:)).to be_nil }
      expect(member(owner)[:credit]).to eq(200)
      expect(db[Sequel[:integration][:emails]].where(template: "reward_kept", recipient: email).count).to eq(1)
      expect { described_class.keep_for(db, order_id: order, email: fresh_email) }.to raise_error(Rewards::NotClaimable)
      expect { described_class.keep_for(db, order_id: order, email: "nope") }.to raise_error(BuyerAccounts::InvalidRequest)
    end

    it "ends after thirty days, and forgets the address" do
      cashback
      order = pay(2_000, buyer_id: nil)
      described_class.keep_for(db, order_id: order, email: fresh_email)
      db[Rewards::VISITS].where(merchant_id: merchant).update(claim_until: Sequel.lit("now() - '1 minute'::INTERVAL"))
      expect(described_class.unclaimed(db, order_id: order)).to be_nil
      expect { described_class.claim(db, order_id: order, buyer_id: buyer) }.to raise_error(Rewards::NotClaimable)
      described_class.expire(db, limit: 1000)
      expect(db[Rewards::VISITS].where(merchant_id: merchant).get(%i[claim_until claim_email])).to eq([nil, nil])
      expect(described_class.results(db, merchant)).to include(unclaimed: 1, visits: 0, members: 0)
    end
  end

  it "stays right through a random mix of paying, refunding, bouncing, disputing and claiming" do
    random = Random.new(Integer(ENV.fetch("SEED", Random.new_seed % 100_000)))
    @seed = random.seed
    random.rand < 0.5 ? cashback : coffee_card
    wallet = new_wallet(balance: 1_000_000, owner_id: buyer)
    open = []
    orders = []
    refunds = []
    disputed = []
    reward = -> { [member&.fetch(:credit).to_i, 0].max.then { |credit| credit.zero? ? 0 : random.rand(0..credit) } }
    60.times do
      case random.rand(9)
      when 0..1 then open << [id = new_order(merchant, random.rand(700..3_000)), start(id, reward: [reward.call, 600].min)]
      when 2
        order, attempt = open.delete_at(random.rand(open.size)) unless open.empty?
        next unless order

        random.rand < 0.3 ? decline(attempt) : (answer(attempt, "succeeded") && orders << order)
      when 3
        Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: id = new_order(merchant, amount = random.rand(50..3_000)),
                                     wallet_id: wallet, reward: [reward.call, amount].min)
        orders << id
      when 4 then orders << pay(random.rand(300..3_000), buyer_id: nil)
      when 5..6
        refunds.concat(refund(orders.sample(random:), random.rand(1..900))) if orders.any?
      when 7
        id = (orders - disputed).select { |o| payments(o).any? { it[:method] == "CARD" } }.sample(random:) or next
        disputed << id
        dispute(id, "needs_response")
        dispute(id, %w[won lost].sample(random:)) if random.rand < 0.7
      when 8
        random.rand < 0.5 && refunds.any? ? bounce(refunds.select { it["status"] == "PENDING" }.sample(random:) || next) : described_class.claim(db, order_id: orders.sample(random:) || next, buyer_id: buyer)
      end
    rescue Refunds::NotRefundable, Rewards::NotClaimable
      next
    end
  end
end
