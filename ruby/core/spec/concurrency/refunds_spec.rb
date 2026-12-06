# frozen_string_literal: true

RSpec.describe "Concurrent refunds", :db do
  let(:merchant) { new_merchant }

  def paid(amount)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(merchant, amount),
                                 wallet_id: new_wallet(balance: amount)).fetch("payment_id")
  end

  def refund(payment_id, amount, key: SecureRandom.uuid)
    Refunds.create(db, actor: "spec", key:, payment_id:, amount: usd(amount))
  end

  it "completes only one of two $50 refunds racing against an $80 capture, leaving $30, and a replay creates nothing" do
    payment_id = paid(8_000)
    keys = [SecureRandom.uuid, SecureRandom.uuid]

    results = race(2) { |i| refund(payment_id, 5_000, key: keys[i]) }

    winner = results.index { |result| result.is_a?(Hash) }
    expect(results.grep(Hash).size).to eq(1)
    expect(results.grep_v(Hash)).to all(be_a(Refunds::NotRefundable))
    expect(Refunds.remaining(db, Payments.find!(db, payment_id))).to eq(3_000)

    expect(refund(payment_id, 5_000, key: keys[winner])).to eq(results[winner])
    expect(db[Refunds::TABLE].where(payment_id:).count).to eq(1)
  end

  it "never refunds more than was captured when many small refunds race" do
    payment_id = paid(1_000)

    results = race(8) { refund(payment_id, 300) }

    expect(results.grep(Hash).size).to eq(3)
    expect(results.grep_v(Hash)).to all(be_a(Refunds::NotRefundable))
    expect(db[Refunds::TABLE].where(payment_id:).sum(:amount)).to eq(900)
    expect(Funds.merchant_pending_balance(db, merchant, "USD")).to eq(100)
  end

  it "applies one refund when the same request is retried concurrently" do
    payment_id = paid(1_000)
    key = SecureRandom.uuid

    results = race(4) { refund(payment_id, 600, key:) }

    expect(results.grep(Hash).uniq.size).to eq(1)
    expect(db[Refunds::TABLE].where(payment_id:).count).to eq(1)
  end
end
