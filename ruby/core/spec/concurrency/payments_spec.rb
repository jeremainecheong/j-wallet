# frozen_string_literal: true

RSpec.describe "Concurrent wallet payments", :db do
  def pay(order_id, wallet_id)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id:)
  end

  it "pays an order exactly once when several buyers race for it" do
    merchant = new_merchant(fee_bps: 100)
    order_id = new_order(merchant, 2_000)
    buyers = Array.new(6) { new_wallet(balance: 5_000) }

    results = race(6) { |i| pay(order_id, buyers[i]) }

    expect(results.grep(Hash).size).to eq(1)
    expect(results.grep_v(Hash)).to all(be_a(Orders::NotPayable))
    expect(db[Payments::TABLE].where(order_id:).count).to eq(1)
    expect(buyers.sum { |buyer| balance_of(buyer) }).to eq((6 * 5_000) - 2_000)
    expect(Funds.merchant_pending_balance(db, merchant, "USD")).to eq(1_980)
  end

  it "lets one wallet pay only as many orders as its balance covers" do
    merchant = new_merchant
    buyer = new_wallet(balance: 10_000)
    orders = Array.new(8) { new_order(merchant, 3_000) }

    results = race(8) { |i| pay(orders[i], buyer) }

    expect(results.grep(Hash).size).to eq(3)
    expect(results.grep_v(Hash)).to all(be_a(Ledger::InsufficientFunds))
    expect(balance_of(buyer)).to eq(1_000)
    expect(orders.count { |id| Orders.find!(db, id)[:status] == "COMPLETED" }).to eq(3)
  end
end
