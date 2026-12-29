# frozen_string_literal: true

require_relative "support/bank_helpers"

RSpec.describe BankTopups, :db do
  include BankHelpers

  let(:buyer_id) { new_buyer }
  let(:wallet) { Wallet.open(db, owner_id: buyer_id, currency: "USD") }
  let(:account) { link_bank(buyer_id) }

  def topup(amount, bank: account, to: wallet)
    start_bank_topup(to, bank, amount)
  end

  def row(started) = Topups.find!(db, started.dig("topup", "id"))
  def owed = Wallet::Owed.amount(db, wallet)

  describe "what is usable when" do
    it "gives nothing until Stripe has accepted the payment" do
      topup(5_000)
      expect(balance_of(wallet)).to eq(0)
    end

    it "gives a verified buyer up to $100 at once and the rest when the bank pays" do
      before = platform_balance("bank_in_transit")
      started = topup(15_000)
      report(started, "processing")

      expect(balance_of(wallet)).to eq(10_000)
      expect(row(started)).to include(status: "PENDING", advanced: 10_000, expected_on: Date)
      expect(platform_balance("bank_in_transit") - before).to eq(-10_000)

      report(started, "succeeded")
      expect(balance_of(wallet)).to eq(15_000)
      expect(row(started)).to include(status: "SUCCEEDED")
      expect(platform_balance("bank_in_transit")).to eq(before)
    end

    it "clears a top-up that was all usable at once without touching the wallet again" do
      started = topup(4_000)
      report(started, "processing")
      report(started, "succeeded")

      expect(balance_of(wallet)).to eq(4_000)
      expect(Wallet.activity(db, wallet_id: wallet).entries.map(&:kind)).to eq([:bank_top_up])
    end

    it "credits everything when it clears for a buyer who is not verified" do
      other = new_buyer(verified: false)
      to = Wallet.open(db, owner_id: other, currency: "USD")
      started = topup(5_000, bank: link_bank(other), to:)
      report(started, "processing")
      expect(balance_of(to)).to eq(0)

      report(started, "succeeded")
      expect(balance_of(to)).to eq(5_000)
    end

    it "gives up to $500 once a bank top-up has arrived" do
      report(topup(1_000), "succeeded")
      report(topup(60_000), "processing")

      expect(balance_of(wallet)).to eq(1_000 + 50_000)
    end

    it "counts everything already ahead" do
      report(topup(7_000), "processing")
      report(topup(7_000), "processing")

      expect(balance_of(wallet)).to eq(10_000)
      expect(described_class.overview(db, wallet_id: wallet)).to have_attributes(held: 10_000, incoming: have_attributes(size: 2))
    end

    it "shares the advance between buyers who linked the same bank account" do
      other = new_buyer
      to = Wallet.open(db, owner_id: other, currency: "USD")
      report(topup(9_000, bank: link_bank(buyer_id, fingerprint: "shared-#{buyer_id}")), "processing")
      report(topup(9_000, bank: link_bank(other, fingerprint: "shared-#{buyer_id}"), to:), "processing")

      expect(balance_of(to)).to eq(1_000)
    end

    it "never gives more than the limit when payments are accepted at the same moment" do
      started = Array.new(4) { topup(6_000) }
      results = race(4) { |i| report(started[i], "processing") }

      expect(results.grep(StandardError)).to be_empty
      expect(balance_of(wallet)).to eq(10_000)
    end

    it "applies each report once, in any order" do
      started = topup(5_000)
      report(started, "processing")
      report(started, "succeeded")
      report(started, "processing")
      report(started, "succeeded")

      expect(balance_of(wallet)).to eq(5_000)
    end
  end

  describe "sending money that has not arrived" do
    let(:friend) { new_wallet }

    def send_money(amount)
      Wallet.transfer(db, actor: "spec", key: SecureRandom.uuid, from_wallet_id: wallet, to_wallet_id: friend,
                          amount: usd(amount))
    end

    it "does not let it pay a request for money either" do
      email = db[BuyerAccounts::ACCOUNTS].where(buyer_id:).get(:email)
      report(started = topup(5_000), "processing")
      asked = MoneyRequests.create(db, actor: "spec", key: SecureRandom.uuid, requester_id: new_buyer, total: usd(1_500),
                                       own_share: 0, shares: [{ email:, amount_minor: 1_500 }],
                                       note: "Dinner", order_id: nil)
      request_id = MoneyRequests.ask!(db, asked)[:shares].first[:id]
      pay = -> { MoneyRequests.pay(db, actor: "spec", key: SecureRandom.uuid, request_id:, buyer_id:) }

      expect(&pay).to raise_error(Identity::LimitExceeded) { |e| expect(e.code).to eq("funds_not_cleared") }
      report(started, "succeeded")
      pay.call
      expect(balance_of(wallet)).to eq(3_500)
    end

    it "lets it be spent in shops but not sent to people" do
      Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(2_000))
      started = topup(5_000)
      report(started, "processing")

      expect { send_money(2_001) }.to raise_error(Identity::LimitExceeded, /send up to .*20/) { |e|
        expect(e.code).to eq("funds_not_cleared")
      }
      send_money(2_000)
      pay_shop(wallet, 1_000)
      report(started, "succeeded")
      send_money(4_000)
      expect(balance_of(wallet)).to eq(0)
    end
  end

  describe "a payment that comes back" do
    it "is named for a few days when nothing had been given ahead, since no money moved" do
      report(topup(1_000), "succeeded")
      report(topup(60_000), "processing")
      late = topup(3_000)
      report(late, "processing")
      expect(described_class.overview(db, wallet_id: wallet).unpaid).to be_empty

      bounce(late, "insufficient_funds")

      expect(described_class.overview(db, wallet_id: wallet).unpaid)
        .to contain_exactly(include("amount_minor" => 3_000, "bank_name" => be_a(String)))
    end

    it "takes back what is still there" do
      before = platform_balance("bank_in_transit")
      started = topup(8_000)
      report(started, "processing")
      bounce(started, "insufficient_funds")

      expect(balance_of(wallet)).to eq(0)
      expect(owed).to eq(0)
      expect(row(started)).to include(status: "RETURNED", return_code: "insufficient_funds", shortfall: 0)
      expect(platform_balance("bank_in_transit")).to eq(before)
    end

    it "records what was already spent as owed and collects it from the next top-up" do
      started = topup(8_000)
      report(started, "processing")
      pay_shop(wallet, 5_000)
      bounce(started, "insufficient_funds")

      expect(balance_of(wallet)).to eq(0)
      expect(owed).to eq(5_000)
      expect { topup(1_000) }.to raise_error(Identity::LimitExceeded) { |e| expect(e.code).to eq("money_owed") }

      card = Topups.start(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(6_000),
                              stripe_payment_method_id: "pm_card_visa")
      report(card, "succeeded")
      expect(balance_of(wallet)).to eq(1_000)
      expect(owed).to eq(0)
      expect(Wallet.activity(db, wallet_id: wallet).entries.map(&:kind)).to include(:owed_repaid, :top_up_returned)
    end

    it "collects from money that arrives another way, once" do
      started = topup(8_000)
      report(started, "processing")
      pay_shop(wallet, 8_000)
      bounce(started, "insufficient_funds")
      Wallet.fund_for_test(db, actor: "spec", key: SecureRandom.uuid, wallet_id: wallet, amount: usd(3_000))

      race(4) { Wallet::Owed.collect_all(db) }
      expect(balance_of(wallet)).to eq(0)
      expect(owed).to eq(5_000)
      expect(ledger_debt(wallet)).to eq(-5_000)
    end

    it "gives nothing ahead for a while after a payment came back" do
      started = topup(1_000)
      report(started, "processing")
      bounce(started, "insufficient_funds")
      report(topup(1_000), "processing")

      expect(balance_of(wallet)).to eq(0)
    end

    it "stops using an account its bank has closed" do
      started = topup(1_000)
      report(started, "processing")
      bounce(started, "account_closed")

      expect { topup(1_000) }.to raise_error(Identity::LimitExceeded) { |e| expect(e.code).to eq("bank_account_blocked") }
    end

    it "fails quietly when Stripe never took the payment" do
      started = topup(1_000)
      Payments::CardPayments.fail(db, attempt_id: started.dig("payment_attempt", "attempt_id"), code: "x", message: "x")

      expect(row(started)).to include(status: "FAILED")
    end
  end

  describe "limits" do
    it "allows five on their way at once" do
      5.times { topup(100) }
      expect { topup(100) }.to raise_error(Identity::LimitExceeded) { |e| expect(e.code).to eq("too_many_bank_topups") }
    end

    it "refuses somebody else's account, and amounts under a dollar" do
      stranger = link_bank(new_buyer)
      expect { topup(1_000, bank: stranger) }.to raise_error(BankAccounts::NotFound)
      expect { topup(99) }.to raise_error(Topups::InvalidRequest)
    end

    it "starts one top-up per key" do
      key = SecureRandom.uuid
      results = race(3) do
        described_class.start(db, actor: "spec", key:, wallet_id: wallet, bank_account_id: account, amount: usd(500))
      end
      expect(results.map { |r| r.dig("topup", "id") }.uniq.size).to eq(1)
    end
  end

  describe BankTopups::Calendar do
    # [accepted, arrives]
    {
      "a Tuesday before New Year" => ["2026-12-29T15:00:00Z", "2027-01-05"],
      "after nine in the evening in New York" => ["2026-12-30T02:30:00Z", "2027-01-06"],
      "a weekend" => ["2026-06-06T12:00:00Z", "2026-06-12"],
      "Independence Day on a Saturday" => ["2026-06-30T12:00:00Z", "2026-07-06"],
      "Thanksgiving" => ["2026-11-24T12:00:00Z", "2026-12-01"]
    }.each do |name, (accepted, arrives)|
      it "counts business days from #{name}" do
        expect(described_class.arrival(Time.iso8601(accepted))).to eq(Date.iso8601(arrives))
      end
    end
  end
end
