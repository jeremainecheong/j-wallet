# frozen_string_literal: true

RSpec.describe Wallet::Limits, :db do
  def transfer(from, to, amount, key: SecureRandom.uuid)
    Wallet.transfer(db, actor: "spec", key:, from_wallet_id: from, to_wallet_id: to, amount: usd(amount))
  end

  def topup(wallet, amount)
    Topups.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(amount),
                     stripe_payment_method_id: "pm_card_visa")
  end

  def basic_wallet(balance: 0)
    wallet = new_wallet(verified: false)
    Identity.submit_profile(db, actor: "spec", key: SecureRandom.uuid, buyer_id: owner_of(wallet), first_name: "Bea",
                                last_name: "Basic", country: "US")
    Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(balance)) if balance.positive?
    wallet
  end

  def limit_code
    yield
    nil
  rescue Identity::LimitExceeded => e
    e.code
  end

  describe "P2P transfers" do
    it "needs at least a profile to send" do
      sender = new_wallet(verified: false, balance: 1_000)
      expect(limit_code { transfer(sender, new_wallet, 100) }).to eq("verification_required")
      expect(balance_of(sender)).to eq(1_000)
    end

    it "caps BASIC senders per transfer and per 30 days" do
      sender = basic_wallet(balance: 2_000_00)
      expect(limit_code { transfer(sender, new_wallet, 500_01) }).to eq("send_limit_exceeded")
      transfer(sender, new_wallet, 500_00)
      transfer(sender, new_wallet, 500_00)
      error = begin
        transfer(sender, new_wallet, 1)
      rescue Identity::LimitExceeded => e
        e
      end
      expect(error.code).to eq("send_limit_exceeded")
      expect(error.message).to include("USD 1000.00 per 30 days", "USD 0.00 is left")
    end

    it "lets VERIFIED buyers send large amounts" do
      sender = new_wallet(balance: 50_000_00)
      transfer(sender, new_wallet, 10_000_00)
      transfer(sender, new_wallet, 10_000_00)
      expect(limit_code { transfer(sender, new_wallet, 10_000_01) }).to eq("send_limit_exceeded")
    end

    it "keeps an unverified recipient under their balance cap" do
      sender = new_wallet(balance: 1_000_00)
      recipient = new_wallet(verified: false)
      transfer(sender, recipient, 200_00)
      expect(limit_code { transfer(sender, recipient, 50_01) }).to eq("recipient_balance_limit_exceeded")
      transfer(sender, recipient, 50_00)
      expect(balance_of(recipient)).to eq(250_00)
    end

    it "stops a restricted sender until ops lift the restriction" do
      sender = new_wallet(balance: 1_000)
      restriction = Identity.restrict(db, actor: "ops", key: SecureRandom.uuid, buyer_id: owner_of(sender),
                                          product: "send_money", reason: "review")
      expect(limit_code { transfer(sender, new_wallet, 100) }).to eq("buyer_restricted")
      Identity.lift_restriction(db, actor: "ops", restriction_id: restriction["restriction_id"])
      expect(limit_code { transfer(sender, new_wallet, 100) }).to be_nil
    end

    it "holds the 30-day limit when sends race" do
      sender = basic_wallet(balance: 2_000_00)
      results = race(6) { transfer(sender, new_wallet, 400_00) }
      expect(results.count { |r| r.is_a?(Hash) }).to eq(2)
      expect(results.grep(Exception).map { |e| e.is_a?(Identity::LimitExceeded) ? e.code : e }.uniq)
        .to eq(["send_limit_exceeded"])
      expect(balance_of(sender)).to eq(1_200_00)
    end
  end

  describe "top-ups" do
    it "counts pending top-ups against an unverified buyer's 30-day limit" do
      wallet = new_wallet(verified: false)
      topup(wallet, 150_00)
      topup(wallet, 100_00)
      expect(limit_code { topup(wallet, 50) }).to eq("topup_limit_exceeded")
    end

    it "frees the window when a top-up fails" do
      wallet = new_wallet(verified: false)
      started = topup(wallet, 250_00)
      attempt = db[Sequel[:payments][:payment_attempts]].where(id: started.dig("payment_attempt", "attempt_id")).first
      Jwallet::Shared::Db.transaction(db) { Topups.settlement.failed(db, attempt) }
      expect(limit_code { topup(wallet, 250_00) }).to be_nil
    end

    it "keeps the balance under the cap, counting money already in the wallet" do
      wallet = new_wallet(verified: false, balance: 200_00)
      expect(limit_code { topup(wallet, 50_01) }).to eq("balance_limit_exceeded")
      expect(limit_code { topup(wallet, 50_00) }).to be_nil
    end

    it "stops a restricted buyer" do
      wallet = new_wallet
      Identity.restrict(db, actor: "ops", key: SecureRandom.uuid, buyer_id: owner_of(wallet), product: "top_up", reason: "r")
      expect(limit_code { topup(wallet, 100) }).to eq("buyer_restricted")
    end
  end
end
