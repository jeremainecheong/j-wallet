# frozen_string_literal: true

require "jwallet/core/spending_service"

# Spending reads the purchases of packs/payments, so it is tested here.
RSpec.describe Spending, :db do
  let(:wallet) { new_wallet(balance: 100_000) }
  let(:cafe) { new_merchant }
  let(:books) { new_merchant }

  def key = SecureRandom.uuid

  def pay(shop, amount)
    new_order(shop, amount).tap { Payments.pay_with_wallet(db, actor: "spec", key:, order_id: it, wallet_id: wallet) }
  end

  def pay_by_card(shop, amount)
    order_id = new_order(shop, amount)
    attempt = Payments::CardPayments.start(db, actor: "spec", key:, order_id:, buyer_id: owner_of(wallet),
                                               payment_method_id: "pm_#{SecureRandom.hex(6)}")
    intent = { "id" => "pi_#{SecureRandom.hex(12)}", "object" => "payment_intent", "amount" => amount, "currency" => "usd",
               "status" => "succeeded", "amount_capturable" => 0, "amount_received" => amount,
               "capture_method" => "automatic", "latest_charge" => "ch_#{SecureRandom.hex(4)}", "client_secret" => "s",
               "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"], "jwallet_order_id" => order_id } }
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "api")
    order_id
  end

  def refund(order_id, amount)
    Refunds.create_for_order(db, actor: "spec", key:, order_id:, amount: usd(amount))
  end

  def backdate(order_id, interval)
    db[Sequel[:payments][:payments]].where(order_id:).update(created_at: Sequel.lit("now() - ?::INTERVAL", interval))
  end

  def months(count = 2) = described_class.months(db, wallet_id: wallet, time_zone: "UTC", months: count)
  def budget(amount_minor, **) = described_class.set_budget(db, wallet_id: wallet, amount_minor:, time_zone: "UTC", **)

  def check
    db[Spending::BUDGETS].where(wallet_id: wallet).select_map(:id).count { described_class::Check.new(db).call(it) }
  end

  def told
    db[Sequel[:integration][:outbox]].where(partition_key: wallet, event_type: "wallet.budget.reached")
                                     .order(:created_at).map { JSON.parse(it[:payload]).slice("level", "spent_minor") }
  end

  it "adds up balance and card purchases by month and shop, less what came back" do
    coffee = pay(cafe, 1_000)
    pay(cafe, 500)
    pay_by_card(books, 4_000)
    refund(coffee, 400)
    refund(pay(books, 700), 700)
    backdate(pay(cafe, 9_000), "40 days")
    names = months(3).last.shops.map { it.slice(:merchant_id, :amount, :purchases) }
    expect(names).to eq([{ merchant_id: books, amount: 4_000, purchases: 2 }, { merchant_id: cafe, amount: 1_100, purchases: 2 }])
    expect(months(3).last).to have_attributes(month: Time.now.utc.strftime("%Y-%m"), amount: 5_100)
    expect(months(3).first(2).sum(&:amount)).to eq(9_000)
  end

  it "starts a month at midnight where the buyer is" do
    # The first moment of this month in UTC is still last month in Honolulu.
    order = pay(cafe, 800)
    start = "date_trunc('month', now() AT TIME ZONE 'UTC') AT TIME ZONE 'UTC'"
    db[Sequel[:payments][:payments]].where(order_id: order).update(created_at: Sequel.lit(start))
    there = described_class.months(db, wallet_id: wallet, time_zone: "Pacific/Honolulu", months: 3)
    expect(months(3).last.amount).to eq(800)
    expect(there.find { it.amount == 800 }.month).to be < months.last.month
  end

  it "tells the owner once at 80% and once at the whole budget, for everything and for one shop" do
    budget(10_000)
    budget(2_000, merchant_id: cafe)
    pay(cafe, 1_700)
    expect(check).to eq(1)
    order = pay(books, 8_300)
    expect([check, check]).to eq([1, 0])
    refund(order, 5_000)
    check
    pay(books, 5_000)
    expect(check).to eq(0)
    expect(told).to eq([{ "level" => 80, "spent_minor" => 1_700 }, { "level" => 100, "spent_minor" => 10_000 }])
  end

  it "says nothing about what the owner saw when setting the budget, and starts again next month" do
    pay(cafe, 900)
    budget(1_000)
    expect(check).to eq(0)
    db[Spending::BUDGETS].where(wallet_id: wallet).update(told_month: "2020-01")
    expect(check).to eq(1)
    budget(500)
    expect(check).to eq(0)
  end

  it "keeps one budget for each shop, and lets go of one set to nothing" do
    2.times { budget(3_000, merchant_id: cafe) }
    budget(9_000)
    kept = described_class.budgets(db, wallet_id: wallet).map { it.values_at(:merchant_id, :amount) }
    expect(kept).to eq([[nil, 9_000], [cafe, 3_000]])
    budget(0)
    expect(described_class.budgets(db, wallet_id: wallet).size).to eq(1)
  end

  it "refuses what makes no sense" do
    expect { budget(-1) }.to raise_error(described_class::InvalidRequest)
    expect { budget(5, merchant_id: SecureRandom.uuid) }.to raise_error(described_class::NotFound)
    expect do
      described_class.months(db, wallet_id: wallet, time_zone: "Mars/One")
    end.to raise_error(described_class::InvalidRequest)
  end

  describe Jwallet::Core::SpendingService do
    it "answers with months and how each budget stands" do
      v1 = Jwallet::Core::V1
      service = described_class.new(db:)
      pay(cafe, 1_200)
      service.set_budget(v1::SetBudgetRequest.new(wallet_id: wallet, merchant_id: cafe, amount_minor: 5_000, time_zone: "UTC"),
                         nil)
      answer = service.get_spending(v1::GetSpendingRequest.new(wallet_id: wallet, time_zone: "UTC"), nil)
      expect(answer.months.size).to eq(6)
      expect(answer.months.last).to have_attributes(amount_minor: 1_200, purchases: 1)
      expect(answer.budgets.first).to have_attributes(merchant_id: cafe, amount_minor: 5_000, spent_minor: 1_200)
      expect(service.check_budgets(v1::CheckBudgetsRequest.new(limit: 1), nil)).to have_attributes(told: be_between(0, 1))
    end
  end
end
