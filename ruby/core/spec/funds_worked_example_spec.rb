# frozen_string_literal: true

# MaplePay guide, chapter 3: two sales, one refund, one hold, one deposit,
# end to end through real wallet payments and platform fees.
RSpec.describe Funds, :db do
  let(:merchant) { new_merchant }
  let(:buyer) { new_wallet(balance: 100_000) }

  def pay(amount, fee_bps)
    db[Merchants::TABLE].where(id: merchant).update(fee_bps:)
    Payments.pay_with_wallet(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(merchant, amount), wallet_id: buyer)
  end

  def balances = described_class.balances(db, merchant, "USD")
  def platform(purpose) = Ledger.platform_account(db, purpose, "USD")

  def move(from, to, amount)
    Jwallet::Shared::Db.transaction(db) do
      Ledger.post(db, kind: "spec", reference_type: "spec", reference_id: SecureRandom.uuid, currency: "USD",
                      entries: [[from, -amount], [to, amount]])
    end
  end

  it "reproduces the worked example: $125 position, $10 held and $115 available to pay out" do
    expect(pay(10_000, 300)).to include("fee_minor" => 300)                    # capture A: +$97
    expect(pay(5_000, 400)).to include("fee_minor" => 200)                     # capture B: +$48
    pending = described_class.merchant_account_id(db, merchant, :pending, "USD")
    move(pending, platform("refund_in_transit"), 2_000)                        # refund: -$20
    expect(balances[:pending]).to eq(12_500)

    expect(described_class.release_pending(db, merchant_id: merchant, currency: "USD", as_of: Time.now + 5))
      .to include("amount_minor" => 12_500, "reserved_minor" => 0)
    described_class.place_hold(db, actor: "spec", key: SecureRandom.uuid, merchant_id: merchant, amount: usd(1_000),
                                   reason: "review")

    expect(balances).to eq(pending: 0, available: 11_500, held: 1_000, reserved: 0, total: 12_500)
    expect(described_class.available_balance(db, merchant, "USD")).to eq(11_500)
    available = described_class.merchant_account_id(db, merchant, :available, "USD")
    expect { move(available, platform("stripe_available"), 11_501) }.to raise_error(Ledger::InsufficientFunds)

    move(available, platform("stripe_available"), 11_500)                      # disburse the available amount
    expect(balances).to include(available: 0, held: 1_000, total: 1_000)
  end
end
