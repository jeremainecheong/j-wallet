# frozen_string_literal: true

RSpec.describe Payments::StripeSettlements, :db do
  # recon.stripe_balance_txns comes from 0004_recon.sql; the recon thread's
  # migration adds the columns this job reads. Add them here until it lands.
  before do
    db.run(<<~SQL)
      ALTER TABLE recon.stripe_balance_txns
        ADD COLUMN IF NOT EXISTS stripe_account STRING NOT NULL DEFAULT 'platform',
        ADD COLUMN IF NOT EXISTS status STRING
    SQL
    # What others left in a shared database, such as yesterday's "available tomorrow", would count as this example's.
    described_class.post_available(db, on_error: ->(*) {})
  end

  def mirror(available_on:, type: "charge", amount: 4_000, fee: 146, status: "pending", account: "platform")
    id = "txn_#{SecureRandom.hex(8)}"
    db[described_class::BALANCE_TXNS].insert(stripe_txn_id: id, type:, amount:, fee:, currency: "usd",
                                             status:, available_on:, stripe_account: account)
    id
  end

  def settled?(txn_id) = db[described_class::TABLE].where(stripe_txn_id: txn_id).count == 1

  it "moves available charges from Stripe pending to available and books Stripe's fee, once" do
    before = %w[stripe_pending stripe_available stripe_fees].to_h { |p| [p, platform_balance(p)] }
    # Mirrored status may lag; available_on decides.
    txn = mirror(available_on: Time.now - 60, status: "pending")

    described_class.post_available(db)
    described_class.post_available(db)

    expect(settled?(txn)).to be(true)
    journal_id = db[described_class::TABLE].where(stripe_txn_id: txn).get(:journal_id)
    expect(journal_sums([journal_id])).to eq([0])
    expect(platform_balance("stripe_pending") - before["stripe_pending"]).to eq(4_000)
    expect(platform_balance("stripe_available") - before["stripe_available"]).to eq(-3_854)
    expect(platform_balance("stripe_fees") - before["stripe_fees"]).to eq(-146)
  end

  it "moves a refund, and one the bank sent back, out of Stripe pending too" do
    before = %w[stripe_pending stripe_available].to_h { |p| [p, platform_balance(p)] }
    mirror(available_on: Time.now - 60, type: "refund", amount: -1_500, fee: 0)

    described_class.post_available(db)

    expect(platform_balance("stripe_pending") - before["stripe_pending"]).to eq(-1_500)
    expect(platform_balance("stripe_available") - before["stripe_available"]).to eq(1_500)

    mirror(available_on: Time.now - 60, type: "refund_failure", amount: 1_500, fee: 0)
    described_class.post_available(db)

    expect(platform_balance("stripe_pending")).to eq(before["stripe_pending"])
    expect(platform_balance("stripe_available")).to eq(before["stripe_available"])
  end

  it "waits for available_on and skips other types and connected accounts" do
    future = mirror(available_on: Time.now + 86_400)
    payout = mirror(available_on: Time.now - 60, type: "payout")
    connected = mirror(available_on: Time.now - 60, account: "acct_123")

    described_class.post_available(db)

    expect([future, payout, connected].map { |id| settled?(id) }).to eq([false, false, false])
  end

  it "skips a transaction it cannot post, reports it, and posts the ones behind it" do
    bad = mirror(available_on: Time.now - 7_200)
    db[described_class::BALANCE_TXNS].where(stripe_txn_id: bad).update(currency: "xxx")
    good = Array.new(3) { mirror(available_on: Time.now - 60) }
    failed = []

    described_class.post_available(db, limit: 1, on_error: ->(txn, _error) { failed << txn[:stripe_txn_id] })

    expect(good).to all(satisfy { settled?(it) })
    expect(failed).to include(bad)
    expect(settled?(bad)).to be(false)
  ensure
    db[described_class::BALANCE_TXNS].where(stripe_txn_id: bad).delete
  end

  it "posts each transaction once when several workers run together" do
    txn = mirror(available_on: Time.now - 60)
    rows = db[described_class::BALANCE_TXNS].where(stripe_txn_id: txn).all
    results = race(4) { described_class.post(db, rows.first) }

    expect(results.count(true)).to eq(1)
    expect(settled?(txn)).to be(true)
  end
end
