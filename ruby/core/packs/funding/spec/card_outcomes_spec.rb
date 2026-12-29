# frozen_string_literal: true

# End to end through card payments: a PaymentIntent outcome applied by
# Payments::CardPayments reaches the funding and top-up settlements.
RSpec.describe Funding, :db do
  let(:buyer_id) { SecureRandom.uuid }
  let(:wallet) { Wallet.open(db, owner_id: buyer_id, currency: "USD") }
  let(:merchant) { new_merchant(fee_bps: 290) }

  def apply(attempt, status, **extra)
    intent = {
      "id" => "pi_#{attempt['attempt_id'].delete('-')[0, 24]}", "object" => "payment_intent",
      "amount" => attempt["amount_minor"], "currency" => "usd", "status" => status, "capture_method" => "automatic",
      "amount_received" => status == "succeeded" ? attempt["amount_minor"] : 0,
      "latest_charge" => "ch_#{attempt['attempt_id'][0, 8]}", "metadata" => { "jwallet_attempt_id" => attempt["attempt_id"] }
    }.merge(extra)
    Payments::CardPayments.apply_payment_intent(db, attempt_id: attempt["attempt_id"], payment_intent: intent, source: "webhook")
  end

  def declined = { "last_payment_error" => { "code" => "card_declined", "decline_code" => "generic_decline" } }

  def split_order
    Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(6_000))
    order_id = new_order(merchant, 10_000)
    FundingPlans.approve(db, actor: "spec", key: SecureRandom.uuid, order_id:, buyer_id:, wallet_id: wallet,
                             wallet_amount: 6_000, stripe_payment_method_id: "pm_card_visa", card_amount: 4_000)
    [order_id, FundingPlans.execute(db, actor: "spec", key: SecureRandom.uuid, order_id:).fetch("payment_attempt")]
  end

  it "completes a split order when its card leg succeeds" do
    order_id, attempt = split_order

    expect(apply(attempt, "succeeded")).to include("status" => "CAPTURED")
    expect(Orders.find!(db, order_id)).to include(status: "COMPLETED")
    expect(db[Payments::TABLE].where(order_id:).select_map(:method)).to contain_exactly("WALLET", "CARD")
    expect(Funds.merchant_pending_balance(db, merchant, "USD")).to eq(9_710)
  end

  it "gives the wallet leg back and reopens the order when the card is declined" do
    order_id, attempt = split_order

    apply(attempt, "requires_payment_method", **declined)
    expect(apply(attempt, "canceled")).to include("status" => "DECLINED")
    expect(Orders.find!(db, order_id)).to include(status: "CREATED")
    expect(balance_of(wallet)).to eq(6_000)
    expect(FundingPlans.latest_for_order(db, order_id)).to include(status: "FAILED", failure_code: "generic_decline")
  end

  it "credits a top-up when its card payment succeeds" do
    result = Topups.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(2_500),
                              stripe_payment_method_id: "pm_card_visa")

    apply(result.fetch("payment_attempt"), "succeeded")

    expect(balance_of(wallet)).to eq(2_500)
    expect(Topups.find!(db, result.dig("topup", "id"))).to include(status: "SUCCEEDED")
  end
end
