# frozen_string_literal: true

require_relative "../packs/funding/spec/support/bank_helpers"

# A top-up Stripe takes back after it was credited: how a card chargeback and
# a bank payment that bounces late both arrive.
RSpec.describe Topups, "taken back after they arrived", :db do
  include BankHelpers

  let(:buyer_id) { new_buyer }
  let(:wallet) { Wallet.open(db, owner_id: buyer_id, currency: "USD") }

  def dispute(started, reason:)
    attempt = db[Payments::CardPayments::ATTEMPTS].where(id: started.dig("payment_attempt", "attempt_id")).first
    amount = attempt[:amount]
    object = {
      "id" => "du_#{attempt[:id].delete('-')}", "object" => "dispute", "status" => "lost", "amount" => amount,
      "currency" => "usd", "reason" => reason, "charge" => "py_x", "created" => Time.now.to_i,
      "payment_intent" => attempt[:stripe_payment_intent_id], "evidence_details" => { "due_by" => nil },
      "balance_transactions" => [{ "id" => "txn_1", "amount" => -amount, "fee" => 1500, "reporting_category" => "dispute" }]
    }
    Disputes.apply_stripe_dispute(db, dispute: object)
  end

  def row(started) = Topups.find!(db, started.dig("topup", "id"))

  it "takes back what is left of a bank top-up and records the rest as owed, once" do
    losses = platform_balance("dispute_losses")
    started = start_bank_topup(wallet, link_bank(buyer_id), 8_000)
    report(started, "succeeded")
    pay_shop(wallet, 3_000)
    2.times { dispute(started, reason: "debit_not_authorized") }

    expect(balance_of(wallet)).to eq(0)
    expect(Wallet::Owed.amount(db, wallet)).to eq(3_000)
    expect(row(started)).to include(status: "RETURNED", return_code: "debit_not_authorized", shortfall: 3_000)
    # Only Stripe's dispute fee is left for the platform.
    expect(platform_balance("dispute_losses") - losses).to eq(-1_500)
    expect(BankAccounts.list(db, buyer_id:).first).to include("status" => "BLOCKED")
  end

  it "takes back a card top-up that is charged back" do
    card = Topups.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(6_000),
                            stripe_payment_method_id: "pm_card_visa")
    report(card, "succeeded")
    dispute(card, reason: "fraudulent")

    expect(balance_of(wallet)).to eq(0)
    expect(row(card)).to include(status: "RETURNED")
  end

  it "waits for a top-up that has not been credited yet" do
    started = start_bank_topup(wallet, link_bank(buyer_id), 8_000)
    report(started, "processing")

    expect { dispute(started, reason: "insufficient_funds") }.to raise_error(Topups::NotFound)
  end
end
