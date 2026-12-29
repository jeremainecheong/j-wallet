# frozen_string_literal: true

require_relative "support/bank_helpers"

RSpec.describe AutoTopups, :db do
  include BankHelpers

  let(:buyer_id) { new_buyer }
  let(:wallet) { Wallet.open(db, owner_id: buyer_id, currency: "USD") }
  let(:account) { link_bank(buyer_id) }

  def turn_on(**changes)
    described_class.set(db, wallet_id: wallet, bank_account_id: account, threshold: 2_000, amount: 5_000, monthly_cap: 10_000,
                            **changes)
  end

  def fund(amount) = Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(amount))
  def mine = db[Topups::TABLE].where(wallet_id: wallet, auto: true)
  def next_day = db[described_class::TABLE].where(wallet_id: wallet).update(last_run_at: Time.now - (21 * 3600))

  # Other examples leave rules behind; a pass may start theirs as well.
  def pass
    before = mine.count
    described_class.run_due(db)
    mine.count - before
  end

  it "adds money once when the balance is low, and returns the payment to run" do
    turn_on
    attempts = described_class.run_due(db)

    attempt = attempts.find { |a| a["attempt_id"] == mine.get(:payment_attempt_id) }
    expect(attempt).to include("payment_type" => "us_bank_account", "amount_minor" => 5_000)
    expect(mine.count).to eq(1)
    expect(db[Sequel[:integration][:emails]].where(dedupe_key: "auto_top_up/#{mine.get(:id)}").count).to eq(1)
  end

  it "leaves a wallet with enough money alone" do
    turn_on
    fund(2_000)
    expect(pass).to eq(0)
  end

  it "starts one top-up when passes overlap" do
    turn_on
    results = race(4) { described_class.run_due(db) }
    expect(results.grep(StandardError)).to be_empty
    expect(mine.count).to eq(1)
  end

  it "waits a day, and does not add more while enough is on its way" do
    turn_on
    pass
    expect(pass).to eq(0)
    next_day
    expect(pass).to eq(0)
  end

  it "stops at the monthly limit and says so" do
    turn_on(monthly_cap: 5_000)
    pass
    mine.update(status: "SUCCEEDED")
    next_day
    expect(pass).to eq(0)
    expect(described_class.find(db, wallet)).to include("status" => "ON", "skipped_reason" => "monthly_limit")
  end

  it "pauses when a payment comes back, until the buyer turns it on again" do
    turn_on
    attempt = described_class.run_due(db).find { |a| a["attempt_id"] == mine.get(:payment_attempt_id) }
    report({ "payment_attempt" => attempt }, "processing")
    bounce({ "payment_attempt" => attempt }, "insufficient_funds")

    expect(described_class.find(db, wallet)).to include("status" => "PAUSED", "paused_reason" => "returned")
    next_day
    expect(pass).to eq(0)
    turn_on
    expect(pass).to eq(1)
  end

  it "ends with the bank account it uses, and when turned off" do
    turn_on
    BankAccounts.remove(db, buyer_id:, id: account)
    expect(described_class.find(db, wallet)).to be_nil
    expect(pass).to eq(0)
  end

  describe "from a saved card" do
    let(:card) do
      SavedPaymentMethods.record(db, buyer_id:, stripe_payment_method_id: "pm_#{SecureRandom.hex(8)}", brand: "visa",
                                     last4: "4242", exp_month: 1, exp_year: 2040).fetch("id")
    end

    def start = described_class.run_due(db).find { |a| a["attempt_id"] == mine.get(:payment_attempt_id) }
    def emails(kind) = db[Sequel[:integration][:emails]].where(dedupe_key: "#{kind}/#{mine.get(:id)}").count

    before { turn_on(bank_account_id: nil, card_id: card) }

    it "charges it as somebody who is not here, and the money is there at once" do
      attempt = start
      expect(attempt).to include("recurring" => "RENEWAL", "amount_minor" => 5_000)
      expect(attempt["stripe_customer_id"]).to start_with("cus_")
      report({ "payment_attempt" => attempt }, "succeeded", "latest_charge" => "ch_1")
      expect(balance_of(wallet)).to eq(5_000)
      expect(emails("auto_top_up")).to eq(0)
    end

    it "pauses and says so when the card declines" do
      report({ "payment_attempt" => start }, "requires_payment_method",
             "last_payment_error" => { "code" => "card_declined", "message" => "Declined" })
      expect(described_class.find(db, wallet)).to include("status" => "PAUSED", "paused_reason" => "card_declined")
      expect(emails("auto_top_up_stopped")).to eq(1)
      next_day
      expect(pass).to eq(0)
    end

    it "pauses when the card is gone" do
      SavedPaymentMethods.remove(db, buyer_id:, id: card)
      expect(pass).to eq(0)
      expect(described_class.find(db, wallet)).to include("paused_reason" => "card_removed")
    end

    it "takes one source, and only the owner's card" do
      expect { turn_on(card_id: card) }.to raise_error(Topups::InvalidRequest)
      expect { turn_on(bank_account_id: nil) }.to raise_error(Topups::InvalidRequest)
      other = Wallet.open(db, owner_id: new_buyer, currency: "USD")
      expect { described_class.set(db, wallet_id: other, card_id: card, threshold: 2_000, amount: 5_000, monthly_cap: 5_000) }
        .to raise_error(SavedPaymentMethods::NotFound)
    end
  end

  it "refuses rules that make no sense" do
    expect { turn_on(monthly_cap: 4_999) }.to raise_error(Topups::InvalidRequest)
    expect { turn_on(threshold: 0) }.to raise_error(Topups::InvalidRequest)
    expect { turn_on(bank_account_id: link_bank(new_buyer)) }.to raise_error(BankAccounts::NotFound)
  end
end
