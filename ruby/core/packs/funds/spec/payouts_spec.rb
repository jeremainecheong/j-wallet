# frozen_string_literal: true

RSpec.describe Payouts, :db do
  let(:merchant) { new_merchant }
  let(:destination) { { stripe_account_id: "acct_spec", payouts_enabled: true, eligible: true, reasons: [] } }

  around do |example|
    previous = described_class.destination_lookup
    described_class.destination_lookup = ->(_db, _merchant_id) { destination }
    example.run
  ensure
    described_class.destination_lookup = previous
  end

  # Credits the merchant's available account the way a funds release does.
  def credit_available(amount, merchant_id = merchant)
    Jwallet::Shared::Db.transaction(db) do
      available = Payouts::Accounts.available(db, merchant_id, "USD")
      Ledger.post(db, kind: "spec_release", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                      entries: [[Ledger.platform_account(db, "test_funding", "USD"), -amount], [available, amount]])
    end
  end

  def available(merchant_id = merchant)
    Jwallet::Shared::Db.transaction(db) { Ledger.balance(db, Payouts::Accounts.available(db, merchant_id, "USD")) }
  end

  def in_transit(merchant_id = merchant)
    Jwallet::Shared::Db.transaction(db) { Ledger.balance(db, Payouts::Accounts.in_transit(db, merchant_id, "USD")) }
  end

  def create(key: SecureRandom.uuid, minimum: 1)
    described_class.create(db, actor: "spec", key:, merchant_id: merchant, currency: "USD", minimum:)
  end

  def outbox_types(payout_id)
    db[Jwallet::Shared::Outbox::TABLE].where(partition_key: payout_id).order(:created_at).select_map(:event_type)
  end

  def journals(payout_id) = db[Ledger::JOURNALS].where(reference_type: "funds.payout", reference_id: payout_id).select_map(:id)

  describe ".create" do
    it "moves the whole available balance to in transit and claims every component" do
      credit_available(3_000)
      credit_available(1_500)

      payout = create

      expect(payout).to include("amount_minor" => 4_500, "status" => "PENDING", "component_count" => 2,
                                "stripe_account_id" => "acct_spec")
      expect(available).to eq(0)
      expect(in_transit).to eq(4_500)
      expect(journal_sums([payout["journal_id"]])).to eq([0])
      expect(outbox_types(payout["payout_id"])).to eq(["payout.created"])
    end

    it "answers a replay with the payout as it is now, so nobody transfers a released payout again" do
      credit_available(1_000)
      key = "payout-#{merchant}-USD-2026-12-29"
      id = create(key:)["payout_id"]
      described_class.mark_failed(db, payout_id: id, failure_code: "balance_insufficient")
      described_class.release(db, payout_id: id)

      expect(create(key:)).to include("payout_id" => id, "status" => "RELEASED")
      expect(described_class.find!(db, id)[:workflow_id]).to eq(key)
    end

    it "replays a retried request instead of paying out twice" do
      credit_available(1_000)
      key = SecureRandom.uuid
      first = create(key:)
      expect(create(key:)).to eq(first)
      expect(db[Payouts::PAYOUTS].where(merchant_id: merchant).count).to eq(1)
    end

    it "pays out only what arrived since the last payout" do
      credit_available(1_000)
      create
      credit_available(250)

      second = create

      expect(second).to include("amount_minor" => 250, "component_count" => 1)
    end

    it "skips merchants below the minimum, without a connected account, or not eligible" do
      credit_available(99)
      expect(create(minimum: 100)).to include("payout_id" => nil, "reason" => /below the minimum/)

      destination[:eligible] = false
      destination[:reasons] = ["requirements past due"]
      expect(create).to include("payout_id" => nil, "reason" => /requirements past due/)

      described_class.destination_lookup = ->(_db, _id) {}
      expect(create).to include("payout_id" => nil, "reason" => /no connected account/)
      expect(available).to eq(99)
    end

    it "refuses suspended merchants" do
      credit_available(100)
      db[Merchants::TABLE].where(id: merchant).update(status: "SUSPENDED")
      expect { create }.to raise_error(Merchants::InvalidRequest, /SUSPENDED/)
    end

    it "lets only one of two concurrent payouts claim the same money" do
      credit_available(2_000)
      results = race(4) { create }
      payouts = results.select { |r| r.is_a?(Hash) && r["payout_id"] }

      expect(payouts.sum { |p| p["amount_minor"] }).to eq(2_000)
      expect(available).to eq(0)
      expect(in_transit).to eq(2_000)
    end
  end

  describe ".list" do
    it "pages through one merchant's payouts newest first" do
      credit_available(1_000)
      first = create
      credit_available(2_000)
      second = create

      page, has_more = described_class.list(db, merchant_id: merchant, limit: 1)
      expect(page.map { it["payout_id"] }).to eq([second["payout_id"]])
      expect(page.first).to include("amount_minor" => 2_000, "created_at" => a_string_matching(/\A\d{4}-/))
      expect(has_more).to be(true)
      rest, = described_class.list(db, merchant_id: merchant, starting_after: second["payout_id"])
      expect(rest.map { it["payout_id"] }).to eq([first["payout_id"]])
      expect(described_class.list(db, merchant_id: new_merchant).first).to eq([])
    end
  end

  describe "evidence from Stripe" do
    let(:payout) do
      credit_available(5_000)
      create
    end
    let(:id) { payout.fetch("payout_id") }
    let(:tr) { "tr_#{SecureRandom.hex(8)}" }
    let(:po) { "po_#{SecureRandom.hex(8)}" }
    let(:trr) { "trr_#{SecureRandom.hex(8)}" }

    it "settles a transferred, paid payout and balances every journal" do
      connect_before = platform_balance("connect_balances")
      stripe_before = platform_balance("stripe_available")

      described_class.record_transfer(db, payout_id: id, stripe_transfer_id: tr)
      described_class.record_payout_sent(db, payout_id: id, stripe_payout_id: po)
      paid = described_class.mark_paid(db, payout_id: id, stripe_payout_id: po)

      expect(paid).to include("status" => "PAID", "stripe_transfer_id" => tr, "stripe_payout_id" => po)
      expect(in_transit).to eq(0)
      expect(platform_balance("connect_balances")).to eq(connect_before)
      expect(platform_balance("stripe_available") - stripe_before).to eq(5_000)
      expect(journal_sums(journals(id))).to all(eq(0))
      expect(outbox_types(id)).to eq(%w[payout.created payout.paid])
    end

    it "applies repeated evidence once" do
      2.times { described_class.record_transfer(db, payout_id: id, stripe_transfer_id: tr) }
      2.times { described_class.mark_paid(db, payout_id: id, stripe_payout_id: po) }
      expect(journals(id).size).to eq(3)
    end

    it "refuses conflicting evidence and steps out of order" do
      expect { described_class.mark_paid(db, payout_id: id, stripe_payout_id: po) }.to raise_error(Payouts::Conflict, /PENDING/)
      described_class.record_transfer(db, payout_id: id, stripe_transfer_id: tr)
      expect do
        described_class.record_transfer(db, payout_id: id,
                                            stripe_transfer_id: "tr_#{SecureRandom.hex(8)}")
      end.to raise_error(Payouts::Conflict, /#{tr}/)
      expect { described_class.record_transfer(db, payout_id: id, stripe_transfer_id: "nope") }.to raise_error(Payouts::InvalidRequest)
      expect { described_class.release(db, payout_id: id) }.to raise_error(Payouts::Conflict, /TRANSFERRED/)
    end

    it "releases straight back to available when Stripe rejected the transfer" do
      released = described_class.release(db, payout_id: id)
      expect(released).to include("status" => "RELEASED")
      expect(available).to eq(5_000)
      expect(in_transit).to eq(0)
    end

    it "records why Stripe rejected the transfer, then releases without a reversal" do
      described_class.mark_failed(db, payout_id: id, failure_code: "balance_insufficient")
      released = described_class.release(db, payout_id: id)
      expect(released).to include("status" => "RELEASED", "failure_code" => "balance_insufficient")
      expect(available).to eq(5_000)
      expect(in_transit).to eq(0)
      expect(outbox_types(id)).to eq(%w[payout.created payout.failed payout.released])
    end

    it "returns, reverses and releases a payout that failed after it was paid" do
      stripe_before = platform_balance("stripe_available")
      connect_before = platform_balance("connect_balances")
      described_class.record_transfer(db, payout_id: id, stripe_transfer_id: tr)
      described_class.mark_paid(db, payout_id: id, stripe_payout_id: po)

      described_class.mark_failed(db, payout_id: id, failure_code: "account_closed")
      expect(in_transit).to eq(5_000)
      expect { described_class.release(db, payout_id: id) }.to raise_error(Payouts::InvalidRequest, /trr_/)
      described_class.release(db, payout_id: id, stripe_reversal_id: trr)

      expect(available).to eq(5_000)
      expect(in_transit).to eq(0)
      expect(platform_balance("stripe_available")).to eq(stripe_before)
      expect(platform_balance("connect_balances")).to eq(connect_before)
      expect(journal_sums(journals(id))).to all(eq(0))
      expect(outbox_types(id)).to eq(%w[payout.created payout.paid payout.failed payout.released])
    end

    it "pays out released money again in the next payout, as a component" do
      described_class.release(db, payout_id: id)
      again = create
      expect(again).to include("amount_minor" => 5_000, "component_count" => 1)
      kinds = described_class.explain(db, again["payout_id"])["components"].map { |c| c["kind"] }
      expect(kinds).to eq(["payout_released"])
    end
  end

  describe ".explain" do
    it "lists the components and reports the payout complete when they reconcile" do
      credit_available(700)
      credit_available(300)
      explanation = described_class.explain(db, create["payout_id"])

      expect(explanation["components"].map { |c| c["amount_minor"] }).to contain_exactly(700, 300)
      expect(explanation["components"].map { |c| c["reference_type"] }).to all(eq("spec"))
      expect(explanation).to include("components_total_minor" => 1_000, "complete" => true)
    end

    it "rejects unknown payouts" do
      expect { described_class.explain(db, SecureRandom.uuid) }.to raise_error(Payouts::NotFound)
    end
  end

  describe ".due" do
    it "lists merchants with enough available money" do
      credit_available(500)
      other = new_merchant
      credit_available(50, other)
      due = described_class.due(db, currency: "USD", minimum: 100)
      expect(due).to include(merchant)
      expect(due).not_to include(other)
    end

    it "lists them a page at a time" do
      credit_available(500)
      credit_available(500, new_merchant)
      all = described_class.due(db, currency: "USD")
      expect(described_class.due(db, currency: "USD", after: all[-3], limit: 1)).to eq([all[-2]])
      expect(described_class.due(db, currency: "USD", after: all[-1], limit: 1)).to eq([])
    end
  end
end
