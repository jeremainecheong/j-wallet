# frozen_string_literal: true

RSpec.describe Refunds, ".create_for_order", :db do
  let(:merchant) { new_merchant(fee_bps: 290) }
  let(:buyer_id) { SecureRandom.uuid }
  let(:wallet) { Wallet.open(db, owner_id: buyer_id, currency: "USD") }
  let(:order_id) { new_order(merchant, 5_000) }

  # A split order: 2,400 from the wallet, 2,600 by card, both captured.
  before do
    Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(2_400))
    FundingPlans.approve(db, actor: "spec", key: SecureRandom.uuid, order_id:, buyer_id:, wallet_id: wallet,
                             wallet_amount: 2_400, stripe_payment_method_id: "pm_card_visa", card_amount: 2_600)
    attempt_id = FundingPlans.execute(db, actor: "spec", key: SecureRandom.uuid, order_id:).dig("payment_attempt", "attempt_id")
    attempt = db[Sequel[:payments][:payment_attempts]].where(id: attempt_id).first
    Jwallet::Shared::Db.transaction(db) do
      FundingPlans.settlement.captured(db, attempt, { amount_minor: 2_600, stripe_charge_id: "ch_s", payment_intent_id: "pi_s" })
    end
  end

  def refund(amount: nil, key: SecureRandom.uuid)
    described_class.create_for_order(db, actor: "spec", key:, order_id:, amount: amount && usd(amount))
  end

  def methods_of(refunds) = refunds.map { [Payments.find!(db, it["payment_id"])[:method], it["amount_minor"], it["status"]] }

  it "refunds the card leg first, then the wallet leg, one refund per payment" do
    first = refund(amount: 2_000)
    second = refund(amount: 1_500)

    expect(methods_of(first)).to eq([["CARD", 2_000, "PENDING"]])
    expect(methods_of(second)).to eq([["CARD", 600, "PENDING"], ["WALLET", 900, "SUCCEEDED"]])
    expect(balance_of(wallet)).to eq(900)
    expect(described_class.for_order(db, order_id).size).to eq(3)
  end

  it "refunds everything that remains on both legs when no amount is given" do
    expect(methods_of(refund)).to eq([["CARD", 2_600, "PENDING"], ["WALLET", 2_400, "SUCCEEDED"]])
    expect { refund }.to raise_error(Refunds::NotRefundable, /fully refunded/)
  end

  it "refuses more than the order has left and replays a retried request" do
    expect { refund(amount: 5_001) }.to raise_error(Refunds::NotRefundable, /exceeds the 5000 remaining/)

    key = SecureRandom.uuid
    first = refund(amount: 100, key:)
    expect(refund(amount: 100, key:)).to eq(first)
    expect(described_class.for_order(db, order_id).size).to eq(1)
  end

  it "refuses an order without a captured payment" do
    expect { described_class.create_for_order(db, actor: "spec", key: SecureRandom.uuid, order_id: new_order(merchant, 100)) }
      .to raise_error(Refunds::NotRefundable, /no captured payment/)
  end
end
