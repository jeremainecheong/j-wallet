# frozen_string_literal: true

RSpec.describe "Concurrent holds and payouts", :db do
  it "never spends the same available money twice" do
    merchant = new_merchant
    order_id = new_order(merchant, 10_000)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id:, wallet_id: new_wallet(balance: 10_000))
    Funds.release_pending(db, merchant_id: merchant, currency: "USD", as_of: Time.now + 5)
    available = Funds.merchant_account_id(db, merchant, :available, "USD")
    payouts = Ledger.platform_account(db, "stripe_available", "USD")

    # Even threads place 2_000 holds; odd threads take 3_000 payout-style debits.
    results = race(8) do |i|
      Jwallet::Shared::Db.transaction(db) do
        if i.even?
          Funds.hold!(db, merchant_id: merchant, currency: "USD", amount_minor: 2_000, reason: "race")
        else
          Ledger.post(db, kind: "spec_payout", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                          entries: [[available, -3_000], [payouts, 3_000]])
        end
      end
    end

    paid_out = results.each_with_index.count { |result, i| i.odd? && result.is_a?(String) }
    balances = Funds.balances(db, merchant, "USD")
    expect(results.each_with_index.select { |_, i| i.even? }.map(&:first)).to all(be_a(Hash))
    expect(results.grep(Exception)).to all(be_a(Ledger::InsufficientFunds))
    expect(balances[:available]).to be >= 0
    expect(balances[:held]).to eq(8_000)
    expect(balances[:total]).to eq(10_000 - (paid_out * 3_000))
  end
end
