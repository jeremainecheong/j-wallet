# frozen_string_literal: true

RSpec.describe Topups, :db do
  let(:wallet) { new_wallet }

  def start(amount = 2_500, key: SecureRandom.uuid, wallet_id: wallet)
    described_class.start(db, actor: "spec", key:, wallet_id:, amount: usd(amount), stripe_payment_method_id: "pm_card_visa")
  end

  def wallet_owner(id) = db[Sequel[:wallet][:wallets]].where(id:).get(:owner_id)

  def attempt_row(id) = db[Sequel[:payments][:payment_attempts]].where(id:).first

  def settle(result, outcome, amount = 2_500)
    attempt = attempt_row(result.dig("payment_attempt", "attempt_id"))
    Jwallet::Shared::Db.transaction(db) do
      if outcome == :captured
        Topups.settlement.captured(db, attempt,
                                   { amount_minor: amount, stripe_charge_id: "ch_spec", payment_intent_id: "pi_spec" })
      else
        Topups.settlement.failed(db, attempt)
      end
    end
  end

  it "creates a pending top-up and a TOPUP card attempt without moving money" do
    result = start

    expect(result["topup"]).to include("status" => "PENDING", "amount_minor" => 2_500, "wallet_id" => wallet)
    expect(attempt_row(result.dig("payment_attempt", "attempt_id")))
      .to include(kind: "TOPUP", wallet_id: wallet, order_id: nil, amount: 2_500, capture_method: "automatic")
    # The attempt records its buyer, so only that buyer can look it up.
    expect(attempt_row(result.dig("payment_attempt", "attempt_id"))).to include(buyer_id: wallet_owner(wallet))
    expect(balance_of(wallet)).to eq(0)
  end

  it "credits the wallet from the platform's Stripe balance on capture, once" do
    stripe_before = platform_balance("stripe_pending")
    result = start

    2.times { settle(result, :captured) }

    topup = described_class.find!(db, result.dig("topup", "id"))
    expect(topup).to include(status: "SUCCEEDED")
    expect(journal_sums([topup[:journal_id]])).to eq([0])
    expect(balance_of(wallet)).to eq(2_500)
    expect(platform_balance("stripe_pending") - stripe_before).to eq(-2_500)
  end

  it "marks the top-up failed on decline and credits nothing" do
    result = start
    settle(result, :failed)
    expect(described_class.find!(db, result.dig("topup", "id"))).to include(status: "FAILED")
    expect(balance_of(wallet)).to eq(0)
  end

  it "never starts a top-up it has already refused, even once there is room for it" do
    key = SecureRandom.uuid
    allow(Wallet::Limits).to receive(:check_topup!).and_raise(Identity::LimitExceeded.new("topup_limit_exceeded", "too much"))
    expect { start(key:) }.to raise_error(Identity::LimitExceeded)
    allow(Wallet::Limits).to receive(:check_topup!)

    expect { start(key:) }.to raise_error(Identity::LimitExceeded, "too much") { |e| expect(e.code).to eq("topup_limit_exceeded") }
    expect(start["topup"]).to include("status" => "PENDING")
  end

  it "refuses an amount too small for Stripe to charge" do
    expect { start(49) }.to raise_error(described_class::InvalidRequest, /at least 50/)
    expect(start(50)["topup"]).to include("amount_minor" => 50)
  end

  it "replays a retried start instead of creating a second attempt" do
    key = SecureRandom.uuid
    first = start(key:)
    expect(start(key:)).to eq(first)
    expect(db[Topups::TABLE].where(wallet_id: wallet).count).to eq(1)
  end

  it "rejects bad amounts, frozen wallets and a missing card" do
    expect { start(0) }.to raise_error(Topups::InvalidRequest)
    expect { start(Topups::MAX_AMOUNT_MINOR + 1) }.to raise_error(Topups::InvalidRequest, /at most/)
    expect do
      described_class.start(db, actor: "spec", key: "k", wallet_id: wallet, amount: usd(50), stripe_payment_method_id: "")
    end.to raise_error(Topups::InvalidRequest, /stripe_payment_method_id/)
    db[Wallet::WALLETS].where(id: wallet).update(status: "FROZEN")
    expect { start }.to raise_error(Wallet::InvalidRequest, /FROZEN/)
  end
end
