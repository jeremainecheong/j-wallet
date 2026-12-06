# frozen_string_literal: true

RSpec.describe Payments, :db do
  let(:merchant) { new_merchant(fee_bps: 290) }
  let(:buyer) { new_wallet(balance: 10_000) }

  def pay(order_id, wallet_id = buyer, key: SecureRandom.uuid)
    described_class.pay_with_wallet(db, actor: "spec", key:, order_id:, wallet_id:)
  end

  describe ".fee_for" do
    it "rounds half up in minor units" do
      expect(described_class.fee_for(4_000, 290)).to eq(116)  # 116.0
      expect(described_class.fee_for(1_250, 290)).to eq(36)   # 36.25
      expect(described_class.fee_for(50, 290)).to eq(1)       # 1.45
      expect(described_class.fee_for(1_000, 0)).to eq(0)
      expect(described_class.fee_for(1_000, 10_000)).to eq(1_000)
    end
  end

  describe ".pay_with_wallet" do
    it "moves the amount from the buyer to the merchant less the platform fee, in one balanced journal" do
      fee_revenue_before = platform_balance("fee_revenue")
      order_id = new_order(merchant, 4_000)

      result = pay(order_id)

      expect(result).to include("order_id" => order_id, "fee_minor" => 116)
      expect(balance_of(buyer)).to eq(6_000)
      expect(Funds.merchant_pending_balance(db, merchant, "USD")).to eq(3_884)
      expect(platform_balance("fee_revenue") - fee_revenue_before).to eq(116)
      expect(journal_sums([result["journal_id"]])).to eq([0])
      expect(Orders.find!(db, order_id)).to include(status: "COMPLETED")
      expect(db[Payments::TABLE].where(order_id:).first).to include(status: "SUCCEEDED", amount: 4_000, fee: 116)
    end

    it "leaves the fee leg out when the merchant pays no fee" do
      free = new_merchant(fee_bps: 0)
      result = pay(new_order(free, 1_000))
      expect(db[Ledger::POSTINGS].where(journal_id: result["journal_id"]).count).to eq(2)
    end

    it "replays a retried request instead of paying twice" do
      order_id = new_order(merchant, 1_000)
      key = SecureRandom.uuid
      first = pay(order_id, key:)
      expect(pay(order_id, key:)).to eq(first)
      expect(balance_of(buyer)).to eq(9_000)
    end

    it "refuses to pay an order twice, even with a new key" do
      order_id = new_order(merchant, 1_000)
      pay(order_id)
      expect { pay(order_id) }.to raise_error(Orders::NotPayable, /COMPLETED/)
      expect(balance_of(buyer)).to eq(9_000)
    end

    it "fails cleanly on insufficient funds and leaves the order payable" do
      order_id = new_order(merchant, 10_001)
      expect { pay(order_id) }.to raise_error(Ledger::InsufficientFunds)
      expect(Orders.find!(db, order_id)).to include(status: "CREATED")
      expect(balance_of(buyer)).to eq(10_000)
    end

    it "rejects a frozen wallet, a suspended merchant, a currency mismatch and AUTHORIZE orders" do
      order_id = new_order(merchant, 100)
      db[Wallet::WALLETS].where(id: buyer).update(status: "FROZEN")
      expect { pay(order_id) }.to raise_error(Wallet::InvalidRequest, /FROZEN/)

      expect { pay(order_id, new_wallet(currency: "EUR")) }.to raise_error(Wallet::InvalidRequest, /EUR/)

      expect { pay(new_order(merchant, 100, intent: "AUTHORIZE"), new_wallet(balance: 500)) }
        .to raise_error(Payments::InvalidRequest, /CAPTURE/)

      db[Merchants::TABLE].where(id: merchant).update(status: "SUSPENDED")
      expect { pay(order_id, new_wallet(balance: 500)) }.to raise_error(Merchants::InvalidRequest, /SUSPENDED/)
    end

    it "rejects unknown orders and wallets" do
      expect { pay(SecureRandom.uuid) }.to raise_error(Orders::NotFound)
      expect { pay(new_order(merchant, 100), SecureRandom.uuid) }.to raise_error(Wallet::NotFound)
    end
  end
end
