# frozen_string_literal: true

# Payouts a shop asks for (Payouts.request), and what protects the money.
RSpec.describe Payouts, :db do
  let!(:merchant) { new_merchant }
  let(:bank) do
    { id: "ba_spec", kind: "bank_account", name: "Spec Bank", last4: "6789", instant: true,
      since: Time.now - 86_400, changed_at: nil }
  end
  let(:destination) { { stripe_account_id: "acct_spec", eligible: true, reasons: [], bank: } }

  around do |example|
    previous = described_class.destination_lookup
    described_class.destination_lookup = ->(_db, _merchant_id) { destination }
    example.run
  ensure
    described_class.destination_lookup = previous
  end

  def credit(amount, bucket: :available)
    Jwallet::Shared::Db.transaction(db) do
      Ledger.post(db, kind: "spec_release", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                      entries: [[Ledger.platform_account(db, "test_funding", "USD"), -amount],
                                [Funds.merchant_account(db, merchant, bucket, "USD"), amount]])
    end
  end

  def balance(purpose)
    account = db[Ledger::ACCOUNTS].where(owner_type: "merchant", owner_id: merchant, purpose:, currency: "USD").get(:id)
    account ? Ledger.balance(db, account) : 0
  end

  def ask(gross, method: "STANDARD", fee: nil, key: SecureRandom.uuid)
    fee ||= method == "INSTANT" ? Payouts::InstantTerms.fee(gross) : 0
    described_class.request(db, actor: "spec", key:, merchant_id: merchant, currency: "USD", gross:, method:, fee:)
  end

  def scheduled = described_class.create(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, currency: "USD")
  def options = described_class.options(db, merchant_id: merchant, currency: "USD")
  def stripe_id(prefix) = "#{prefix}_#{SecureRandom.hex(8)}"

  def send_off(payout, stripe_payout_id: stripe_id("po"))
    id = payout.fetch("payout_id")
    described_class.record_transfer(db, payout_id: id, stripe_transfer_id: stripe_id("tr"))
    described_class.record_payout_sent(db, payout_id: id, stripe_payout_id:, estimated_arrival: Time.now + 1800)
  end

  def land(payout)
    sent = send_off(payout)
    described_class.mark_paid(db, payout_id: sent["payout_id"], stripe_payout_id: sent["stripe_payout_id"])
  end

  # A regular payout has reached the bank, so instant ones are open.
  def prove_bank
    credit(500)
    land(scheduled)
  end

  def refused(code) = raise_error(Payouts::Refused) { |e| expect(e.code).to eq(code) }
  def journals(id) = db[Ledger::JOURNALS].where(reference_type: "funds.payout", reference_id: id).select_map(:id)

  describe "part of the balance" do
    it "leaves the rest available, and later payouts still account for every cent" do
      [3_000, 2_000, 1_000].each { credit(it) }
      first = ask(3_500)

      expect(first).to include("amount_minor" => 3_500, "fee_minor" => 0, "remainder_minor" => 1_500, "component_count" => 2,
                               "origin" => "REQUEST", "bank_last4" => "6789")
      expect([balance("available"), balance("payout_in_transit")]).to eq([2_500, 3_500])
      expect(described_class.explain(db, first["payout_id"])["complete"]).to be(true)

      send_off(first)
      rest = scheduled
      expect(rest).to include("amount_minor" => 2_500, "origin" => "SCHEDULE")
      explained = described_class.explain(db, rest["payout_id"])
      expect(explained["complete"]).to be(true)
      expect(explained["components"].to_h { [it["kind"], it["amount_minor"]] }).to include("payout_remainder" => 1_500)
      expect(balance("available")).to eq(0)
    end

    it "counts what was taken off the balance before what came in" do
      credit(1_000)
      credit(4_000)
      Funds.place_hold(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, reason: "review",
                           amount: Jwallet::Shared::Money.new(amount_minor: 4_500, currency: "USD"))
      expect(ask(500)).to include("amount_minor" => 500, "component_count" => 3, "remainder_minor" => 0)
      expect(balance("available")).to eq(0)
    end

    it "refuses more than the balance, less than a dollar, and a repeat with other numbers" do
      credit(1_000)
      expect { ask(1_001) }.to refused("balance_changed")
      expect { ask(99) }.to raise_error(Payouts::InvalidRequest, /at least/)
      key = SecureRandom.uuid
      first = ask(400, key:)
      expect(ask(400, key:)["payout_id"]).to eq(first["payout_id"])
      expect { ask(500, key:) }.to raise_error(Idempotency::KeyReused)
    end

    it "stays refused for a late copy of the same request, even once the money is there" do
      key = SecureRandom.uuid
      credit(300)
      expect { ask(400, key:) }.to refused("balance_changed")
      credit(5_000)
      expect { ask(400, key:) }.to refused("balance_changed")
      expect(ask(400)).to include("amount_minor" => 400)
    end
  end

  describe "an instant payout" do
    before { prove_bank }

    it "earns its fee only when the money lands" do
      revenue = platform_balance("fee_revenue")
      connect = platform_balance("connect_balances")
      credit(50_000)
      payout = ask(50_000, method: "INSTANT")

      expect(payout).to include("amount_minor" => 49_250, "fee_minor" => 750, "method" => "INSTANT")
      expect(platform_balance("fee_revenue")).to eq(revenue)
      land(payout)
      expect(platform_balance("fee_revenue") - revenue).to eq(750)
      expect(platform_balance("connect_balances")).to eq(connect)
      expect(balance("payout_in_transit")).to eq(0)
      expect(journal_sums(journals(payout["payout_id"]))).to all(eq(0))
      expect(described_class.explain(db, payout["payout_id"])["complete"]).to be(true)
    end

    it "carries on as a standard payout and gives the fee back when it cannot go instantly" do
      revenue = platform_balance("fee_revenue")
      credit(10_000)
      payout = ask(10_000, method: "INSTANT")
      attempt = stripe_id("po")
      send_off(payout, stripe_payout_id: attempt)

      2.times do
        slow = described_class.downgrade(db, payout_id: payout["payout_id"], failure_code: "could_not_process",
                                             stripe_payout_id: attempt)
        expect(slow).to include("method" => "STANDARD", "requested_method" => "INSTANT", "fee_minor" => 0,
                                "waived_fee_minor" => 150,
                                "amount_minor" => 9_850, "stripe_payout_id" => nil, "instant_failure_code" => "could_not_process")
      end
      expect([balance("available"), balance("payout_in_transit")]).to eq([150, 9_850])

      again = stripe_id("po")
      described_class.record_payout_sent(db, payout_id: payout["payout_id"], stripe_payout_id: again)
      described_class.mark_paid(db, payout_id: payout["payout_id"], stripe_payout_id: again)
      expect(platform_balance("fee_revenue")).to eq(revenue)
      expect(balance("payout_in_transit")).to eq(0)
      expect(described_class.explain(db, payout["payout_id"])["complete"]).to be(true)
      expect(scheduled).to include("amount_minor" => 150)
    end

    it "returns the fee with the money when the bank sends it back after it landed" do
      revenue = platform_balance("fee_revenue")
      credit(10_000)
      payout = land(ask(10_000, method: "INSTANT"))
      described_class.mark_failed(db, payout_id: payout["payout_id"], failure_code: "account_closed")
      described_class.release(db, payout_id: payout["payout_id"], stripe_reversal_id: stripe_id("trr"))
      expect(platform_balance("fee_revenue")).to eq(revenue)
      expect([balance("available"), balance("payout_in_transit")]).to eq([10_000, 0])
    end

    it "never charges a fee the person was not shown" do
      credit(10_000)
      expect { ask(10_000, method: "INSTANT", fee: 100) }.to refused("fee_changed")
      expect { ask(10_000, method: "STANDARD", fee: 150) }.to refused("fee_changed")
      expect(balance("available")).to eq(10_000)
    end

    it "is one at a time, and stops at the day's limits" do
      credit(2_000_000)
      expect { ask(1_000_000, method: "INSTANT") }.to refused("instant_amount_too_large")
      first = ask(999_900, method: "INSTANT")
      expect { ask(1_000, method: "INSTANT") }.to refused("in_progress")
      send_off(first)
      expect { ask(1_000) }.to refused("in_progress")
      sent = described_class.find!(db, first["payout_id"])
      described_class.mark_paid(db, payout_id: sent[:id], stripe_payout_id: sent[:stripe_payout_id])
      expect(options).to include("instant_maximum_minor" => 100, "blocked" => nil)
      land(ask(100, method: "INSTANT"))
      expect { ask(100, method: "INSTANT") }.to refused("daily_limit")
      expect(ask(100)).to include("method" => "STANDARD")
    end

    it "waits while several payments are disputed" do
      credit(10_000)
      hold = lambda do
        Jwallet::Shared::Db.transaction(db) do
          Funds.hold!(db, merchant_id: merchant, currency: "USD", amount_minor: 100, reason: "dispute",
                          reference_type: "cases.dispute", reference_id: SecureRandom.uuid)
        end
      end
      2.times { hold.call }
      expect(options["instant_blocked"]).to be_nil
      hold.call
      expect { ask(1_000, method: "INSTANT") }.to refused("open_disputes")
      expect(ask(1_000)).to include("status" => "PENDING")
    end
  end

  describe "bank details" do
    it "opens instant payouts once a regular one has reached the account" do
      credit(5_000)
      expect(options).to include("instant_blocked" => "bank_new", "blocked" => nil)
      expect { ask(1_000, method: "INSTANT") }.to refused("bank_new")
      land(scheduled)
      credit(5_000)
      expect(options["instant_blocked"]).to be_nil
      bank[:since] = Time.now + 1
      expect(options["instant_blocked"]).to eq("bank_new")
    end

    it "sends nothing, not even the regular payout, for a day after they change" do
      credit(5_000)
      bank.update(since: Time.now - 3600, changed_at: Time.now - 3600)
      expect(options).to include("blocked" => "bank_changed", "blocked_until" => a_string_matching(/\A20/))
      expect { ask(1_000) }.to refused("bank_changed")
      expect(scheduled).to include("payout_id" => nil, "reason" => /bank details changed/)
      bank.update(since: Time.now - 90_000, changed_at: Time.now - 90_000)
      expect(scheduled).to include("amount_minor" => 5_000)
    end

    it "says when the bank takes no instant payouts, or is not known yet" do
      credit(5_000)
      bank[:instant] = false
      expect(options["instant_blocked"]).to eq("bank_unsupported")
      destination[:bank] = nil
      expect(options).to include("instant_blocked" => "bank_unknown", "blocked" => nil)
    end
  end

  it "keeps back what the shop owes, on request and by schedule" do
    credit(5_000)
    credit(-1_500, bucket: :pending)
    expect(options).to include("available_minor" => 5_000, "owed_minor" => 1_500, "payable_minor" => 3_500)
    expect { ask(3_501) }.to refused("balance_changed")
    expect(scheduled).to include("amount_minor" => 3_500)
    expect(balance("available")).to eq(1_500)
    expect(scheduled).to include("payout_id" => nil)
  end

  it "refuses a shop that may not receive payouts" do
    credit(5_000)
    destination.update(eligible: false, reasons: ["restricted:review"])
    expect { ask(1_000) }.to refused("not_eligible")
    described_class.destination_lookup = ->(_db, _id) {}
    expect { ask(1_000) }.to refused("not_eligible")
  end

  describe "at the same moment" do
    before { prove_bank }

    it "makes one payout when several people press the button" do
      credit(40_000)
      results = race(6) { ask(10_000, method: "INSTANT") }
      made, refusals = results.partition { it.is_a?(Hash) }
      expect(made.size).to eq(1)
      expect(refusals).to all(be_a(Payouts::Refused).or(be_a(Jwallet::Shared::Db::RetriesExhausted)))
      expect([balance("available"), balance("payout_in_transit")]).to eq([30_000, 10_000])
    end

    it "never pays the same money twice when the daily run starts too" do
      credit(40_000)
      jobs = [-> { ask(40_000) }, -> { scheduled }, -> { ask(15_000) }, -> { scheduled }].each
      lock = Mutex.new
      race(4) { lock.synchronize { jobs.next }.call }
      paid = db[Payouts::PAYOUTS].where(merchant_id: merchant, status: "PENDING").select_map(%i[id amount])
      expect(paid.sum(&:last)).to eq(40_000 - balance("available"))
      expect(balance("payout_in_transit")).to eq(paid.sum(&:last))
      expect(paid.map { |id, _| described_class.explain(db, id)["complete"] }).to all(be(true))
    end
  end

  describe "the schedule" do
    let(:monday) { Date.new(2027, 2, 1) }

    def due?(date) = described_class.due(db, currency: "USD", date:).include?(merchant)
    def set(frequency, **) = described_class.set_schedule(db, merchant_id: merchant, frequency:, **)

    it "pays daily, on a weekday, on a day of the month, or only when asked" do
      credit(1_000)
      expect(due?(monday)).to be(true)
      set("WEEKLY", weekday: 1)
      expect([due?(monday), due?(monday + 1)]).to eq([true, false])
      set("MONTHLY", day_of_month: 31)
      expect([due?(Date.new(2027, 2, 28)), due?(Date.new(2027, 2, 27)), due?(Date.new(2027, 3, 31))]).to eq([true, false, true])
      expect(set("MANUAL")["next_run"]).to be_nil
      expect(due?(monday)).to be(false)
      set("DAILY")
      expect(due?(monday)).to be(true)
    end

    it "refuses days that do not exist" do
      expect { set("WEEKLY", weekday: 8) }.to raise_error(Payouts::InvalidRequest)
      expect { set("MONTHLY", day_of_month: 30) }.to raise_error(Payouts::InvalidRequest)
      expect { set("HOURLY") }.to raise_error(Payouts::InvalidRequest)
    end

    it "knows the next run" do
      weekly = Payouts::Schedule.new(frequency: "WEEKLY", weekday: 1, day_of_month: nil)
      expect(weekly.next_run(Time.utc(2027, 2, 1, 1, 59))).to eq(Time.utc(2027, 2, 1, 2))
      expect(weekly.next_run(Time.utc(2027, 2, 1, 2))).to eq(Time.utc(2027, 2, 8, 2))
      last = Payouts::Schedule.new(frequency: "MONTHLY", weekday: nil, day_of_month: 31)
      expect(last.next_run(Time.utc(2027, 1, 31, 3))).to eq(Time.utc(2027, 2, 28, 2))
    end
  end
end
