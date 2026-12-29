# frozen_string_literal: true

RSpec.describe FundingPlans, :db do
  let(:buyer_id) { SecureRandom.uuid }
  let(:merchant) { new_merchant(fee_bps: 290) }
  let(:wallet) { Wallet.open(db, owner_id: buyer_id, currency: "USD") }
  let(:card) { "pm_card_visa" }

  before do
    verify_buyer(buyer_id)
    Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(6_000))
  end

  def approve(order_id, wallet_amount:, card_amount:, key: SecureRandom.uuid, wallet_id: wallet, payment_method: card)
    described_class.approve(db, actor: "spec", key:, order_id:, buyer_id:,
                                wallet_id: wallet_amount.positive? ? wallet_id : nil, wallet_amount:,
                                stripe_payment_method_id: card_amount.positive? ? payment_method : nil, card_amount:)
  end

  def execute(order_id, key: SecureRandom.uuid) = described_class.execute(db, actor: "spec", key:, order_id:)

  def attempt_row(id) = db[Sequel[:payments][:payment_attempts]].where(id:).first

  def settle_captured(attempt_id, amount)
    Jwallet::Shared::Db.transaction(db) do
      FundingPlans.settlement.captured(db, attempt_row(attempt_id),
                                       { amount_minor: amount, stripe_charge_id: "ch_spec", payment_intent_id: "pi_spec" })
    end
  end

  def settle_failed(attempt_id)
    Jwallet::Shared::Db.transaction(db) { FundingPlans.settlement.failed(db, attempt_row(attempt_id)) }
  end

  def held(wallet_id)
    account = db[Ledger::ACCOUNTS].where(owner_type: "wallet", owner_id: wallet_id, purpose: "held").get(:id)
    account ? Ledger.balance(db, account) : 0
  end

  describe ".options" do
    it "offers wallet, split and card plans from the current balance without reserving it" do
      expect(described_class.options(db, order_id: new_order(merchant, 10_000), wallet_id: wallet,
                                         stripe_payment_method_id: card))
        .to eq([{ "kind" => "SPLIT", "wallet_amount_minor" => 6_000, "card_amount_minor" => 4_000 },
                { "kind" => "CARD", "wallet_amount_minor" => 0, "card_amount_minor" => 10_000 }])
      expect(described_class.options(db, order_id: new_order(merchant, 5_000), wallet_id: wallet).map { it["kind"] })
        .to eq(["WALLET"])
      expect(balance_of(wallet)).to eq(6_000)
    end
  end

  describe "a card part too small for Stripe to charge" do
    it "takes less from the wallet so that the card part can be charged" do
      expect(described_class.options(db, order_id: new_order(merchant, 6_010), wallet_id: wallet,
                                         stripe_payment_method_id: card).first)
        .to eq("kind" => "SPLIT", "wallet_amount_minor" => 5_960, "card_amount_minor" => 50)
    end

    it "offers the card for an order only from the smallest amount it can charge" do
      kinds = [49, 50].map do |amount|
        described_class.options(db, order_id: new_order(merchant, amount), wallet_id: wallet, stripe_payment_method_id: card)
                       .map { it["kind"] }
      end
      expect(kinds).to eq([%w[WALLET], %w[WALLET CARD]])
    end

    it "is refused before the wallet is touched, and the order can still be paid" do
      order_id = new_order(merchant, 6_010)
      expect { approve(order_id, wallet_amount: 6_000, card_amount: 10) }
        .to raise_error(described_class::InvalidRequest, /at least 50/)
      expect(Orders.find!(db, order_id)).to include(status: "CREATED")
      expect(balance_of(wallet)).to eq(6_000)
    end
  end

  describe ".expire_unexecuted" do
    def backdate(plan)
      db[described_class::TABLE].where(id: plan["id"]).update(approved_at: Sequel.lit("now() - INTERVAL '1 hour'"))
    end

    it "reopens the order of a checkout that died between approval and execution, and it can be paid again" do
      order_id = new_order(merchant, 5_000)
      backdate(plan = approve(order_id, wallet_amount: 2_000, card_amount: 3_000))

      expect(described_class.expire_unexecuted(db, older_than: 900)).to be >= 1

      expect(described_class.find!(db, plan["id"])).to include(status: "FAILED", failure_code: "expired")
      expect(Orders.find!(db, order_id)).to include(status: "CREATED")
      expect(balance_of(wallet)).to eq(6_000)
      expect { execute(order_id) }.to raise_error(Orders::NotPayable)
      Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: wallet)
      expect(Orders.find!(db, order_id)).to include(status: "COMPLETED")
    end

    it "leaves fresh and executing plans alone" do
      fresh = new_order(merchant, 5_000)
      approve(fresh, wallet_amount: 2_000, card_amount: 3_000)
      running = new_order(merchant, 5_000)
      backdate(approve(running, wallet_amount: 2_000, card_amount: 3_000))
      execute(running)

      described_class.expire_unexecuted(db, older_than: 900)

      expect([fresh, running].map { Orders.find!(db, it)[:status] }).to eq(%w[APPROVED APPROVED])
      expect { described_class.expire_unexecuted(db, older_than: 0) }.to raise_error(FundingPlans::InvalidRequest)
    end
  end

  describe ".approve" do
    it "records the plan and marks the order APPROVED, superseding an earlier unexecuted plan" do
      order_id = new_order(merchant, 10_000)
      first = approve(order_id, wallet_amount: 6_000, card_amount: 4_000)
      second = approve(order_id, wallet_amount: 0, card_amount: 10_000)

      expect(Orders.find!(db, order_id)).to include(status: "APPROVED")
      expect(described_class.find!(db, first["id"])).to include(status: "SUPERSEDED")
      expect(second).to include("status" => "APPROVED", "card_amount_minor" => 10_000, "wallet_id" => nil)
    end

    it "rejects legs that do not add up, another buyer's wallet and AUTHORIZE orders" do
      order_id = new_order(merchant, 10_000)
      expect do
        approve(order_id, wallet_amount: 6_000, card_amount: 3_000)
      end.to raise_error(FundingPlans::InvalidRequest, /add up/)
      expect { approve(order_id, wallet_amount: 100, card_amount: 9_900, wallet_id: new_wallet) }
        .to raise_error(FundingPlans::InvalidRequest, /belong/)
      expect { approve(new_order(merchant, 100, intent: "AUTHORIZE"), wallet_amount: 100, card_amount: 0) }
        .to raise_error(FundingPlans::InvalidRequest, /CAPTURE/)
      expect(Orders.find!(db, order_id)).to include(status: "CREATED")
    end

    it "refuses an order that a card payment made without a plan is already paying" do
      order_id = new_order(merchant, 5_000)
      Payments::CardPayments.start(db, actor: "spec", key: SecureRandom.uuid, order_id:, payment_method_id: card)

      expect { approve(order_id, wallet_amount: 5_000, card_amount: 0) }.to raise_error(Orders::NotPayable, /already being paid/)

      expect { execute(order_id) }.to raise_error(Orders::NotPayable)
      expect(balance_of(wallet)).to eq(6_000)
    end

    it "refuses a new plan while the card leg of the last one is under way" do
      order_id = new_order(merchant, 5_000)
      approve(order_id, wallet_amount: 0, card_amount: 5_000)
      execute(order_id)

      expect { approve(order_id, wallet_amount: 5_000, card_amount: 0) }.to raise_error(Orders::NotPayable, /already being paid/)
    end
  end

  describe ".execute" do
    it "pays a wallet-only plan at once, with no card attempt" do
      order_id = new_order(merchant, 4_000)
      approve(order_id, wallet_amount: 4_000, card_amount: 0)

      result = execute(order_id)

      expect(result["payment_attempt"]).to be_nil
      expect(result["funding_plan"]).to include("status" => "SUCCEEDED")
      expect(balance_of(wallet)).to eq(2_000)
      expect(Funds.merchant_pending_balance(db, merchant, "USD")).to eq(3_884)
      expect(Orders.find!(db, order_id)).to include(status: "COMPLETED")
    end

    it "holds the wallet leg and creates a card attempt for the card leg only" do
      order_id = new_order(merchant, 10_000)
      plan = approve(order_id, wallet_amount: 6_000, card_amount: 4_000)

      result = execute(order_id)

      attempt = attempt_row(result.dig("payment_attempt", "attempt_id"))
      expect(attempt).to include(order_id:, funding_plan_id: plan["id"], amount: 4_000, stripe_payment_method_id: card)
      expect(result["funding_plan"]).to include("status" => "EXECUTING")
      expect(balance_of(wallet)).to eq(0)
      expect(held(wallet)).to eq(6_000)
      expect(Orders.find!(db, order_id)).to include(status: "APPROVED")
    end

    it "replays a retried execution instead of holding twice" do
      order_id = new_order(merchant, 10_000)
      approve(order_id, wallet_amount: 6_000, card_amount: 4_000)
      key = SecureRandom.uuid
      first = execute(order_id, key:)
      expect(execute(order_id, key:)).to eq(first)
      expect(held(wallet)).to eq(6_000)
    end

    it "fails instead of switching instruments when the balance no longer covers the wallet leg" do
      order_id = new_order(merchant, 10_000)
      approve(order_id, wallet_amount: 6_000, card_amount: 4_000)
      Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: wallet, to_wallet_id: new_wallet, amount: usd(1))

      result = execute(order_id)

      expect(result["payment_attempt"]).to be_nil
      expect(result["funding_plan"]).to include("status" => "FAILED", "failure_code" => "insufficient_funds")
      expect(db[Sequel[:payments][:payment_attempts]].where(order_id:).count).to eq(0)
      expect(held(wallet)).to eq(0)
      expect(balance_of(wallet)).to eq(5_999)
      # The order is payable again, by any path, rather than stuck APPROVED.
      expect(Orders.find!(db, order_id)).to include(status: "CREATED")
      expect(approve(order_id, wallet_amount: 0, card_amount: 10_000)).to include("status" => "APPROVED")
    end

    it "leaves a new merchant payable after its first payment fails for lack of money" do
      new_shop = new_merchant
      failed = new_order(new_shop, 7_000)
      approve(failed, wallet_amount: 7_000, card_amount: 0)
      expect(execute(failed)["funding_plan"]).to include("status" => "FAILED")

      order_id = new_order(new_shop, 1_000)
      approve(order_id, wallet_amount: 1_000, card_amount: 0)

      expect(execute(order_id)["funding_plan"]).to include("status" => "SUCCEEDED")
    end

    it "refuses an order without an approved plan" do
      expect { execute(new_order(merchant, 100)) }.to raise_error(Orders::NotPayable, /approve/)
    end
  end

  describe "settlement" do
    let(:order_id) { new_order(merchant, 10_000) }
    let!(:plan) { approve(order_id, wallet_amount: 6_000, card_amount: 4_000) }
    let!(:attempt_id) { execute(order_id).dig("payment_attempt", "attempt_id") }

    it "on capture pays the merchant both legs, one balanced journal each, and completes the order" do
      fee_before = platform_balance("fee_revenue")
      stripe_before = platform_balance("stripe_pending")

      settle_captured(attempt_id, 4_000)

      payments = db[Payments::TABLE].where(order_id:).to_hash(:method)
      expect(payments["CARD"]).to include(amount: 4_000, fee: 116, payment_attempt_id: attempt_id, funding_plan_id: plan["id"])
      expect(payments["WALLET"]).to include(amount: 6_000, fee: 174, wallet_id: wallet)
      expect(journal_sums(payments.values.map { it[:journal_id] })).to eq([0, 0])
      expect(Funds.merchant_pending_balance(db, merchant, "USD")).to eq(10_000 - 290)
      expect(platform_balance("fee_revenue") - fee_before).to eq(290) # the fee on the whole order
      expect(platform_balance("stripe_pending") - stripe_before).to eq(-4_000)
      expect(held(wallet)).to eq(0)
      expect(Orders.find!(db, order_id)).to include(status: "COMPLETED")
      expect(described_class.find!(db, plan["id"])).to include(status: "SUCCEEDED")
    end

    it "applies an outcome once" do
      settle_captured(attempt_id, 4_000)
      settle_captured(attempt_id, 4_000)
      expect(db[Payments::TABLE].where(order_id:).count).to eq(2)
    end

    it "on decline releases the hold and reopens the order without trying the wallet alone" do
      settle_failed(attempt_id)

      expect(balance_of(wallet)).to eq(6_000)
      expect(held(wallet)).to eq(0)
      expect(db[Payments::TABLE].where(order_id:).count).to eq(0)
      expect(Orders.find!(db, order_id)).to include(status: "CREATED")
      expect(described_class.find!(db, plan["id"])).to include(status: "FAILED")
      expect(approve(order_id, wallet_amount: 0, card_amount: 10_000)).to include("status" => "APPROVED")
    end

    it "refuses a capture that does not match the card leg" do
      expect { settle_captured(attempt_id, 3_999) }.to raise_error(FundingPlans::InvalidRequest, /card leg/)
      expect(held(wallet)).to eq(6_000)
    end
  end

  it "lets only one of two concurrent split orders claim the same wallet money" do
    orders = Array.new(2) { new_order(merchant, 10_000) }
    orders.each { |order_id| approve(order_id, wallet_amount: 6_000, card_amount: 4_000) }

    results = race(2) { |i| execute(orders[i]) }

    statuses = results.map { it.is_a?(Hash) ? it.dig("funding_plan", "status") : it }
    expect(statuses).to contain_exactly("EXECUTING", "FAILED")
    expect(balance_of(wallet)).to eq(0)
    expect(held(wallet)).to eq(6_000)
  end
end
