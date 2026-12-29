# frozen_string_literal: true

RSpec.describe Wallet, :db do
  describe ".open" do
    it "opens one wallet per owner and currency" do
      owner = SecureRandom.uuid
      first = described_class.open(db, owner_id: owner, currency: "USD")
      expect(described_class.open(db, owner_id: owner, currency: "USD")).to eq(first)
      expect(described_class.open(db, owner_id: owner, currency: "EUR")).not_to eq(first)
      expect(described_class.balance(db, first)).to eq(usd(0))
    end

    it "rejects a bad currency" do
      expect { described_class.open(db, owner_id: SecureRandom.uuid, currency: "usd") }.to raise_error(Wallet::InvalidRequest)
    end
  end

  describe ".transfer" do
    let(:alice) { new_wallet(balance: 10_000) }
    let(:bob) { new_wallet }

    def transfer(amount, key: SecureRandom.uuid, from: alice, to: bob)
      described_class.transfer(db, actor: "spec", key:, from_wallet_id: from, to_wallet_id: to, amount:)
    end

    it "moves money with one balanced journal, a transfer row and an outbox event" do
      result = transfer(usd(2_500))
      expect(balance_of(alice)).to eq(7_500)
      expect(balance_of(bob)).to eq(2_500)
      expect(journal_sums([result["journal_id"]])).to eq([0])
      row = db[Wallet::TRANSFERS].where(id: result["transfer_id"]).first
      expect(row).to include(from_wallet_id: alice, to_wallet_id: bob, amount: 2_500, journal_id: result["journal_id"])
      event = db[Sequel[:integration][:outbox]].where(event_type: "wallet.transfer.completed", partition_key: alice).first
      expect(JSON.parse(event[:payload])).to include("transfer_id" => result["transfer_id"], "amount_minor" => 2_500)
    end

    it "applies a retried request once and returns the same result" do
      key = SecureRandom.uuid
      first = transfer(usd(1_000), key:)
      expect(transfer(usd(1_000), key:)).to eq(first)
      expect(balance_of(bob)).to eq(1_000)
    end

    it "rejects reusing a key for a different transfer" do
      key = SecureRandom.uuid
      transfer(usd(1_000), key:)
      expect { transfer(usd(2_000), key:) }.to raise_error(Idempotency::KeyReused)
    end

    it "refuses to overdraw and leaves both balances untouched" do
      expect { transfer(usd(10_001)) }.to raise_error(Ledger::InsufficientFunds)
      expect([balance_of(alice), balance_of(bob)]).to eq([10_000, 0])
    end

    it "never carries out a request it has already refused, even once there is money" do
      key = SecureRandom.uuid
      expect { transfer(usd(500), key:, from: bob, to: alice) }.to raise_error(Ledger::InsufficientFunds)
      transfer(usd(1_000))

      # A copy of the first request that was held up on the way.
      expect { transfer(usd(500), key:, from: bob, to: alice) }.to raise_error(Ledger::InsufficientFunds)
      expect(balance_of(bob)).to eq(1_000)
      transfer(usd(500), from: bob, to: alice)
      expect(balance_of(bob)).to eq(500)
    end

    it "rejects zero, negative, self and cross-currency transfers" do
      expect { transfer(usd(0)) }.to raise_error(Wallet::InvalidRequest)
      expect { transfer(usd(-5)) }.to raise_error(Wallet::InvalidRequest)
      expect { transfer(usd(5), to: alice) }.to raise_error(Wallet::InvalidRequest)
      euro = new_wallet(currency: "EUR")
      expect { transfer(usd(5), to: euro) }.to raise_error(Wallet::InvalidRequest, /EUR/)
    end

    it "rejects unknown wallets" do
      expect { transfer(usd(5), to: SecureRandom.uuid) }.to raise_error(Wallet::NotFound)
      expect { transfer(usd(5), to: "not-a-uuid") }.to raise_error(Wallet::NotFound)
    end

    it "refuses to move money out of a frozen wallet" do
      db[Wallet::WALLETS].where(id: alice).update(status: "FROZEN")
      expect { transfer(usd(5)) }.to raise_error(Wallet::InvalidRequest, /FROZEN/)
    end
  end
end
