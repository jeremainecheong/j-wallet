# frozen_string_literal: true

RSpec.describe Funds, :db do
  let(:merchant) { new_merchant }
  let(:buyer) { new_wallet(balance: 100_000) }

  def pay(merchant_id, amount)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(merchant_id, amount),
                                 wallet_id: buyer)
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

  # MaplePay guide, chapter 3: two sales, one refund, one hold, one deposit.
  it "reproduces the worked example: $125 position, $10 held, $115 available to pay out" do
    db[Merchants::TABLE].where(id: merchant).update(fee_bps: 300)
    pay(merchant, 10_000)                                                       # capture A: +$97
    db[Merchants::TABLE].where(id: merchant).update(fee_bps: 400)
    pay(merchant, 5_000)                                                        # capture B: +$48
    move(account(:pending), platform("refund_in_transit"), 2_000)               # refund: -$20
    expect(balances[:pending]).to eq(12_500)

    expect(release).to include("amount_minor" => 12_500, "reserved_minor" => 0)
    hold(1_000)                                                                 # $10 held, not a fee

    expect(balances).to eq(pending: 0, available: 11_500, held: 1_000, reserved: 0, total: 12_500)
    expect(described_class.available_balance(db, merchant, "USD")).to eq(11_500)
    expect { move(account(:available), platform("stripe_available"), 11_501) }.to raise_error(Ledger::InsufficientFunds)

    move(account(:available), platform("stripe_available"), 11_500) # disburse the available amount
    expect(balances).to include(available: 0, held: 1_000, total: 1_000)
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

  it "validates the reserve policy" do
    expect do
      described_class.set_reserve_policy(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, reserve_bps: 10_001,
                                             reserve_days: 1)
    end.to raise_error(Funds::InvalidRequest, /reserve_bps/)
  end
end
