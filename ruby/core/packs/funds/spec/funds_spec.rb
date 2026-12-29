# frozen_string_literal: true

RSpec.describe Funds, :db do
  let(:merchant) { new_merchant }

  # Stand-in for a payment (which lives in a pack that depends on this one):
  # credits the merchant's pending account. Returns {"journal_id"}.
  def pay(merchant_id, amount)
    journal_id = in_tx do
      pending = described_class.merchant_account(db, merchant_id, :pending, "USD")
      Ledger.post(db, kind: "spec_payment", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                      entries: [[platform("test_funding"), -amount], [pending, amount]])
    end
    { "journal_id" => journal_id }
  end

  def release(merchant_id = merchant) = described_class.release_pending(db, merchant_id:, currency: "USD", as_of: Time.now + 5)

  def balances(merchant_id = merchant) = described_class.balances(db, merchant_id, "USD")

  def account(bucket, merchant_id = merchant) = described_class.merchant_account_id(db, merchant_id, bucket, "USD")

  def in_tx(&) = Jwallet::Shared::Db.transaction(db, &)

  # Stand-in for a journal another pack (refunds, payouts) would post.
  def move(from, to, amount)
    in_tx do
      Ledger.post(db, kind: "spec", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                      entries: [[from, -amount], [to, amount]])
    end
  end

  def platform(purpose) = Ledger.platform_account(db, purpose, "USD")

  def hold(amount, merchant_id = merchant, **)
    in_tx { described_class.hold!(db, merchant_id:, currency: "USD", amount_minor: amount, reason: "risk review", **) }
  end

  describe ".hold!" do
    it "takes from available first, then pending, and the release puts each part back" do
      pay(merchant, 3_000)
      release
      pay(merchant, 2_000)
      result = hold(4_000)

      expect(balances).to eq(pending: -1_000 + 2_000, available: 0, held: 4_000, reserved: 0, total: 5_000)
      expect(db[Funds::HOLDS].where(id: result["hold_id"]).first).to include(from_available: 3_000, from_pending: 1_000)
      expect(journal_sums([result["journal_id"]])).to eq([0])

      journal_id = in_tx { described_class.release_hold!(db, hold_id: result["hold_id"]) }

      expect(balances).to eq(pending: 2_000, available: 3_000, held: 0, reserved: 0, total: 5_000)
      expect(in_tx { described_class.release_hold!(db, hold_id: result["hold_id"]) }).to eq(journal_id)
      expect(described_class.find_hold!(db, result["hold_id"])).to include(status: "RELEASED", end_journal_id: journal_id)
    end

    it "never fails for lack of funds: pending goes negative" do
      hold(500)
      expect(balances).to eq(pending: -500, available: 0, held: 500, reserved: 0, total: 0)
    end

    it "holds once per reference" do
      pay(merchant, 1_000)
      dispute_id = SecureRandom.uuid
      first = hold(600, reference_type: "cases.dispute", reference_id: dispute_id)
      expect(hold(600, reference_type: "cases.dispute", reference_id: dispute_id)).to eq(first)
      expect(balances[:held]).to eq(600)
    end

    it "rejects bad input" do
      expect { hold(0) }.to raise_error(Funds::InvalidRequest, /positive/)
      expect { hold(100, kind: "FEE") }.to raise_error(Funds::InvalidRequest, /kind/)
      expect { hold(100, reference_type: "cases.dispute") }.to raise_error(Funds::InvalidRequest, /together/)
      expect { hold(100, SecureRandom.uuid) }.to raise_error(Funds::NotFound)
    end
  end

  describe ".consume_hold!" do
    it "sends the held money out once and refuses a later release" do
      pay(merchant, 1_000)
      hold_id = hold(800)["hold_id"]
      losses_before = Ledger.balance(db, platform("dispute_losses"))
      consume = lambda {
        in_tx do
          described_class.consume_hold!(db, hold_id:, to_ledger_account_id: platform("dispute_losses"), kind: "dispute_loss")
        end
      }

      journal_id = consume.call

      expect(consume.call).to eq(journal_id)
      expect(Ledger.balance(db, platform("dispute_losses")) - losses_before).to eq(800)
      expect(balances).to include(held: 0, total: 200)
      expect { in_tx { described_class.release_hold!(db, hold_id:) } }.to raise_error(Funds::InvalidState, /CONSUMED/)
    end
  end

  describe ".place_hold and .release_hold" do
    it "replay a retried request instead of holding twice" do
      pay(merchant, 1_000)
      release
      key = SecureRandom.uuid
      place = lambda {
        described_class.place_hold(db, actor: "spec", key:, merchant_id: merchant, amount: usd(300), reason: "manual")
      }

      first = place.call
      expect(place.call).to eq(first)
      expect(balances).to include(available: 700, held: 300)

      released = described_class.release_hold(db, actor: "spec", key: SecureRandom.uuid, hold_id: first["hold_id"])
      expect(released["journal_id"]).not_to be_nil
      expect(balances).to include(available: 1_000, held: 0)
    end
  end

  describe ".release_pending" do
    it "releases each pending posting once and links it back to the payment" do
      payment = pay(merchant, 1_000)
      first = release

      expect(first).to include("amount_minor" => 1_000, "hold_id" => nil)
      expect(release).to be_nil
      expect(balances).to include(pending: 0, available: 1_000)

      released_postings = db[Funds::RELEASE_ITEMS].where(release_id: first["release_id"]).select_map(:posting_id)
      journals = db[Ledger::POSTINGS].where(id: released_postings).select_map(:journal_id)
      expect(journals).to include(payment["journal_id"], first["journal_id"])
    end

    it "releases nothing while refunds outweigh payments" do
      pay(merchant, 1_000)
      move(account(:pending), platform("refund_in_transit"), 1_500)
      expect(release).to be_nil
    end

    it "keeps the rolling reserve and releases it when due" do
      described_class.set_reserve_policy(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, reserve_bps: 1_000,
                                             reserve_days: 0)
      pay(merchant, 10_005)

      result = release

      expect(result).to include("amount_minor" => 10_005, "reserved_minor" => 1_000)
      expect(balances).to eq(pending: 0, available: 9_005, held: 0, reserved: 1_000, total: 10_005)
      expect(described_class.holds(db, merchant_id: merchant)).to contain_exactly(
        include("id" => result["hold_id"], "kind" => "RESERVE", "status" => "ACTIVE", "reference_type" => "funds.release")
      )

      expect(described_class.release_due(db, now: Time.now + 5)).to be >= 1
      expect(balances).to eq(pending: 0, available: 10_005, held: 0, reserved: 0, total: 10_005)
      expect(described_class.find_hold!(db, result["hold_id"])).to include(status: "RELEASED")
    end

    it "does not release a reserve before it is due" do
      described_class.set_reserve_policy(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, reserve_bps: 500,
                                             reserve_days: 30)
      pay(merchant, 2_000)
      hold_id = release["hold_id"]

      described_class.release_due(db, now: Time.now + 5)

      expect(described_class.find_hold!(db, hold_id)).to include(status: "ACTIVE")
      expect(balances).to include(available: 1_900, reserved: 100)
    end
  end

  describe ".release_all_pending" do
    it "releases every merchant with settled pending funds and leaves newer postings pending" do
      other = new_merchant
      pay(merchant, 700)
      pay(other, 300)

      expect(described_class.release_all_pending(db, currency: "USD", as_of: Time.now - 3_600)).to include("merchants" => 0)
      result = described_class.release_all_pending(db, currency: "USD", as_of: Time.now + 5)

      expect(result["merchants"]).to be >= 2
      expect(balances).to include(pending: 0, available: 700)
      expect(balances(other)).to include(pending: 0, available: 300)
    end

    it "releases nothing for a shop whose newer refunds used up its older sales" do
      pay(merchant, 700)
      sleep(0.05)
      settled = Time.now
      sleep(0.05)
      pay(merchant, -700)

      described_class.release_all_pending(db, currency: "USD", as_of: settled)

      expect(balances).to include(pending: 0, available: 0)
    end
  end

  describe ".release_all_pending, when time runs out" do
    it "stops after the shop it is at, and goes on with the next one when asked again" do
      shops = Array.new(3) { |i| "ffffffff-ffff-4fff-#{%w[8 9 a][i]}fff-#{SecureRandom.hex(6)}" }
      shops.each do |shop|
        db[Sequel[:onboarding][:merchants]].insert(id: shop, name: "Last in line")
        pay(shop, 50)
      end
      after = "ffffffff-ffff-4fff-8000-000000000000"
      runs = Array.new(3) do
        described_class.release_all_pending(db, currency: "USD", as_of: Time.now + 5, after:, stop_at: described_class.clock)
                       .tap { |run| after = run.fetch("last") }
      end
      expect(runs.map { |run| run.values_at("merchants", "last") }).to eq(shops.map { |shop| [1, shop] })
      expect(runs.map { |run| run["more"] }).to eq([true, true, false])
    end
  end

  describe ".release_pending, after an earlier release" do
    # A sale of 40 that began before the block and ends after it.
    def during_a_sale
      began = Queue.new
      go_on = Queue.new
      late = Thread.new do
        in_tx do
          db.get(Sequel::CURRENT_TIMESTAMP) # the sale is dated now
          began << true
          go_on.pop
          pending = described_class.merchant_account(db, merchant, :pending, "USD")
          Ledger.post(db, kind: "spec_payment", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                          entries: [[platform("test_funding"), -40], [pending, 40]])
        end
      end
      began.pop
      yield
      go_on << true
      late.join
    end

    it "finds a sale that was being written during that release" do
      pay(merchant, 100)
      release
      during_a_sale do
        pay(merchant, 700)
        expect(release).to include("amount_minor" => 700)
      end
      expect(release).to include("amount_minor" => 40)
      expect(balances).to include(pending: 0, available: 840)
    end

    it "reads only what came since" do
      pay(merchant, 100)
      release
      pay(merchant, 700)
      statements = []
      allow(db).to receive(:log_connection_yield).and_wrap_original do |original, sql, *rest, &block|
        statements << sql
        original.call(sql, *rest, &block)
      end
      release
      expect(statements.grep(/NOT IN \(SELECT/)).to contain_exactly(include('created_at" > '))
    end
  end

  it "validates the reserve policy" do
    expect do
      described_class.set_reserve_policy(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, reserve_bps: 10_001,
                                             reserve_days: 1)
    end.to raise_error(Funds::InvalidRequest, /reserve_bps/)
  end
end
