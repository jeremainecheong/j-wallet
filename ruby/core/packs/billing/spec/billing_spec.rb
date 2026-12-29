# frozen_string_literal: true

RSpec.describe Billing, :db do
  let(:merchant) { new_merchant(fee_bps: 290) }
  let(:account_id) { described_class.account_id_for(db, merchant) }
  let(:start) { Time.now.to_i - (5 * 86_400) }
  let(:subscription_id) { "sub_#{SecureRandom.hex(8)}" }

  def snapshot(plan: "growth", **extra)
    { "id" => subscription_id, "customer" => "cus_#{account_id}", "account_id" => account_id, "status" => "active",
      "cancel_at_period_end" => false, "price_lookup_key" => "jwallet_#{plan}_v2",
      "current_period_start" => start, "current_period_end" => start + (30 * 86_400),
      "card" => { "brand" => "visa", "last4" => "4242", "exp_month" => 12, "exp_year" => 2034 } }
      .merge(extra.transform_keys(&:to_s))
  end

  def sync(at: Time.now, **)
    described_class.apply_subscription(db, snapshot: snapshot(**), observed_at: at.utc.iso8601(6))
  end

  def overview = described_class.overview(db, merchant)

  def pay(amount = 10_000)
    order_id = new_order(merchant, amount)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: amount))
  end

  describe "the catalogue" do
    it "puts three plans on sale, one of them free, and links each paid card rate to more than Stripe's cost" do
      plans = described_class.plans(db)
      expect(plans.map { it["code"] }).to eq(%w[starter growth scale])
      expect(plans.first).to include("monthly_price" => 0, "included_payments" => nil)
      expect(plans).to all(include("card_fee_bps" => be >= 290, "card_fee_fixed" => be >= 30))
    end

    it "does not believe in plans whose publication was rolled back" do
      described_class::Catalog.remember(nil)
      allow(described_class::Catalog).to receive(:sync).and_call_original
      Jwallet::Shared::Db.transaction(db) do
        described_class.plans(db)
        raise Sequel::Rollback
      end
      2.times { described_class.plans(db) }
      expect(described_class::Catalog).to have_received(:sync).twice
    end

    it "refuses to change a published version in place" do
      described_class.plans(db) # publish the real ones first, or an empty database would keep the edited price
      plans = described_class::Catalog.load_file
      plans[1] = plans[1].merge(monthly_price: 1)
      expect { described_class::Catalog.sync(db, plans) }.to raise_error(described_class::InvalidRequest, /raise its version/)
    end
  end

  describe "a merchant without a subscription" do
    it "is on the free plan and keeps the rates it was created with" do
      expect(overview).to include("plan" => include("code" => "starter"), "status" => nil, "pending_plan" => nil, "card" => nil,
                                  "rates" => include("card_fee_bps" => 290, "card_fee_fixed" => 0, "wallet_fee_bps" => 290))
    end

    it "opens one account when asked from several threads at once" do
      ids = race(6) { described_class.account_id_for(db, merchant) }
      expect(ids.uniq).to eq([merchant])
    end

    it "reports an unknown merchant" do
      expect { described_class.overview(db, SecureRandom.uuid) }.to raise_error(Merchants::NotFound)
    end
  end

  describe ".apply_subscription" do
    it "moves the account to the plan and charges its rates from the next payment" do
      expect(sync).to include("plan" => "growth", "subscription_status" => "ACTIVE")
      expect(overview).to include("plan" => include("code" => "growth"), "status" => "active",
                                  "card" => include("last4" => "4242"),
                                  "rates" => { "card_fee_bps" => 290, "card_fee_fixed" => 30, "wallet_fee_bps" => 100,
                                               "wallet_fee_fixed" => 0 })
      expect(pay(10_000)["fee_minor"]).to eq(100)
      expect(db[described_class::RATE_CHANGES].where(merchant_id: merchant).get(:source)).to eq("PLAN")
    end

    it "upgrades at once" do
      sync
      expect(sync(plan: "scale")).to include("plan" => "scale")
      expect(db[described_class::PERIODS].where(account_id:).select_map(:status)).to eq(["OPEN"])
    end

    it "keeps the paid plan until the period ends when the price goes down, then moves" do
      sync(plan: "scale")
      sync(plan: "growth")
      expect(overview).to include("plan" => include("code" => "scale"), "pending_plan" => include("code" => "growth"))

      next_period = start + (30 * 86_400)
      sync(plan: "growth", current_period_start: next_period, current_period_end: next_period + 86_400)
      expect(overview).to include("plan" => include("code" => "growth"), "pending_plan" => nil)
    end

    it "schedules the free plan on cancellation, drops it on resume and lands there when Stripe ends it" do
      sync(cancel_at_period_end: true)
      expect(overview).to include("plan" => include("code" => "growth"), "pending_plan" => include("code" => "starter"))
      sync
      expect(overview["pending_plan"]).to be_nil
      expect(sync(status: "canceled")).to include("plan" => "starter", "subscription_status" => nil)
      expect(overview["rates"]).to include("card_fee_bps" => 330, "wallet_fee_bps" => 150)
    end

    it "keeps the plan while a payment is past due and tells the merchant once" do
      sync
      2.times { sync(status: "past_due") }
      expect(overview).to include("plan" => include("code" => "growth"), "status" => "past_due")
      events = db[Sequel[:integration][:outbox]].where(partition_key: account_id, event_type: "billing.payment_failed")
      expect(events.count).to eq(1)
    end

    it "ignores a snapshot older than the one applied" do
      sync(plan: "scale")
      sync(plan: "growth", at: Time.now - 60)
      expect(overview).to include("plan" => include("code" => "scale"), "pending_plan" => nil)
    end

    it "refuses a second live subscription and ignores someone else's" do
      sync
      expect { sync(id: "sub_other") }.to raise_error(described_class::Conflict, /both live/)
      expect(sync(id: "sub_other", status: "canceled")).to include("plan" => "growth")
      expect(sync(id: "sub_unknown", account_id: nil)).to be_nil
    end
  end

  describe ".plan_change" do
    def kind(code) = described_class.plan_change(db, account_id:, plan_code: code)["kind"]

    it "names the move from each state" do
      expect([kind("starter"), kind("growth")]).to eq(%w[none checkout])
      sync
      expect([kind("starter"), kind("growth"), kind("scale")]).to eq(%w[cancel none upgrade])
      sync(plan: "scale")
      expect(kind("growth")).to eq("downgrade")
      sync(plan: "growth")
      expect(kind("scale")).to eq("resume")
      expect { kind("gold") }.to raise_error(described_class::InvalidRequest, /unknown plan/)
    end
  end

  describe "usage" do
    it "counts orders, not payment legs, and matches with and without stored days" do
      3.times { pay(1_000) }
      from = Time.now - (3 * 86_400)
      to = Time.now + 60
      counted = described_class::Usage.between(db, [merchant], from, to)
      expect(counted).to include("payments" => 3, "volume" => 3_000, "fees" => 87)
      expect(counted["days"].sum { it["payments"] }).to eq(3)

      # Tomorrow's roll-up stores today, and the answer does not change.
      described_class::USAGE_ROLLUPS.then do |t|
        db[t].insert(merchant_id: merchant, rolled_through: (Time.now - (2 * 86_400)).utc.to_date)
      end
      tomorrow = Time.now.utc.to_date + 1
      described_class::Usage.send(:roll_merchant, db, merchant, (Time.now - (2 * 86_400)).utc.to_date, tomorrow)
      expect(db[described_class::USAGE_DAILY].where(merchant_id: merchant).sum(:payments)).to eq(3)
      later = Time.now + (2 * 86_400)
      expect(described_class::Usage.between(db, [merchant], from, later)).to include("payments" => 3, "volume" => 3_000)
    end

    it "counts a long history three months at a time" do
      today = (Time.now - described_class::Usage::SETTLE_SECONDS).utc.to_date
      db[described_class::USAGE_ROLLUPS].insert(merchant_id: merchant, rolled_through: today - 100)
      through = lambda do
        described_class::Usage.roll_up(db, limit: 1_000)
        db[described_class::USAGE_ROLLUPS].where(merchant_id: merchant).get(:rolled_through)
      end
      expect(Array.new(2) { through.call }).to eq([today - 8, today])
    end

    it "bills overage of a finished period once" do
      sync
      db[described_class::PLANS].where(code: "tiny").first ||
        db[described_class::PLANS].insert(code: "tiny", version: 1, name: "Tiny", description: "", position: 9, currency: "USD",
                                          monthly_price: 100, card_fee_bps: 0, card_fee_fixed: 0, wallet_fee_bps: 0,
                                          wallet_fee_fixed: 0, included_payments: 1, overage_price: 25)
      tiny = db[described_class::PLANS].where(code: "tiny").get(:id)
      3.times { pay(1_000) }
      period = db[described_class::PERIODS].where(account_id:)
      period.update(plan_id: tiny, status: "CLOSED")

      charge = described_class.usage_charges(db, account_id).first
      expect(charge).to include("amount" => 50, "currency" => "USD", "description" => /\A2 payments over the 1 included in Tiny/)
      pay(1_000) # after the count: not in this bill
      expect(described_class.usage_charges(db, account_id).first["amount"]).to eq(50)
      expect(described_class.accounts_to_sync(db)).to include(account_id)

      2.times do
        described_class.record_usage_charge(db, period_id: charge["period_id"], stripe_invoice_item_id: "ii_#{account_id}")
      end
      expect(described_class.usage_charges(db, account_id)).to eq([])
      expect(period.get(:status)).to eq("BILLED")
    end

    it "bills nothing for a period inside the allowance" do
      sync
      pay
      sync(status: "canceled")
      expect(described_class.usage_charges(db, account_id)).to eq([])
      expect(db[described_class::PERIODS].where(account_id:).first).to include(status: "BILLED", payments: 1, overage_amount: 0)
    end
  end

  describe ".apply_invoice" do
    def invoice(**extra)
      { "id" => "in_#{account_id}", "customer" => "cus_#{account_id}", "status" => "open", "number" => "JW-1",
        "amount_due" => 4_900, "amount_paid" => 0, "amount_charged" => 0, "currency" => "usd", "created" => Time.now.to_i }
        .merge(extra.transform_keys(&:to_s))
    end

    def apply(at: Time.now, **)
      described_class.apply_invoice(db, snapshot: invoice(**), observed_at: at.utc.iso8601(6))
    end

    it "books a paid invoice as subscription revenue exactly once" do
      sync
      revenue = platform_balance("subscription_revenue")
      apply
      paid = { status: "paid", amount_paid: 4_900, amount_charged: 4_900, paid_at: Time.now.to_i, payment_intent_id: "pi_1" }
      race(4) { apply(**paid) }
      expect(platform_balance("subscription_revenue") - revenue).to eq(4_900)
      row = db[described_class::INVOICES].where(account_id:).first
      expect(journal_sums([row[:journal_id]])).to eq([0])
      expect(described_class.invoices(db,
                                      merchant).first).to include("status" => "paid", "amount_paid" => 4_900, "number" => "JW-1")

      apply(at: Time.now - 60) # a late "open" does not reopen it
      expect(described_class.invoices(db, merchant).first["status"]).to eq("paid")
    end

    it "books nothing when nothing was charged, and ignores strangers" do
      sync
      apply(status: "paid", amount_due: 0)
      expect(db[described_class::INVOICES].where(account_id:).get(:journal_id)).to be_nil
      expect(apply(customer: "cus_stranger")).to be_nil
    end
  end

  describe "limits and agreed rates" do
    it "refuses one more than the plan allows, and allows it after an upgrade" do
      expect { described_class.require_within_limit!(db, account_id, "webhook_endpoints", 5) }
        .to raise_error(described_class::LimitReached,
                        "The Starter plan includes up to 5 webhook endpoints. Upgrade your plan to add more.")
      sync
      described_class.require_within_limit!(db, account_id, "webhook_endpoints", 5)
      sync(plan: "scale")
      described_class.require_within_limit!(db, account_id, "team_members", 10_000)
    end

    it "keeps agreed rates through plan changes until they are cleared" do
      rates = { "card_fee_bps" => 250, "card_fee_fixed" => 10, "wallet_fee_bps" => 50, "wallet_fee_fixed" => 5 }
      expect(described_class.set_custom_rates(db, actor: "ops:ana", merchant_id: merchant, rates:,
                                                  reason: "volume deal")).to eq(rates)
      sync
      expect(overview).to include("custom_rates" => true, "rates" => rates)
      expect(pay(10_000)["fee_minor"]).to eq(55)
      described_class.clear_custom_rates(db, actor: "ops:ana", merchant_id: merchant, reason: "deal over")
      expect(overview["rates"]).to include("card_fee_bps" => 290)
      sources = db[described_class::RATE_CHANGES].where(merchant_id: merchant).order(:created_at).select_map(:source)
      expect(sources).to eq(%w[CUSTOM PLAN])
    end
  end
end
