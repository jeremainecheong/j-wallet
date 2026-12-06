# frozen_string_literal: true

RSpec.describe "Locking guarantees", :db do
  it "runs every transaction SERIALIZABLE, whatever the server default" do
    isolation = Jwallet::Shared::Db.transaction(db) { db.fetch("SHOW transaction_isolation").get(:transaction_isolation) }
    expect(isolation).to eq("serializable")
  end

  it "makes a wallet freeze wait for a payment that has already checked the wallet" do
    wallet_id = new_wallet(balance: 1_000)
    checked = Queue.new

    in_flight = Thread.new do
      Jwallet::Shared::Db.transaction(db) do
        Wallet.lock_for_movement!(db, [wallet_id], "USD")
        checked << :ok
        sleep 1
      end
    end
    checked.pop
    started = Time.now
    db[Wallet::WALLETS].where(id: wallet_id).update(status: "FROZEN")
    in_flight.join

    # Without the shared lock (CockroachDB ignores FOR SHARE under
    # SERIALIZABLE unless enable_shared_locking_for_serializable is on), the
    # freeze would not wait.
    expect(Time.now - started).to be > 0.5
  end

  it "opens one wallet when the same owner opens it many times at once" do
    owner = SecureRandom.uuid

    ids = race(8) { Wallet.open(db, owner_id: owner, currency: "USD") }

    expect(ids.uniq.size).to eq(1)
    expect(ids.first).to be_a(String)
    expect(db[Wallet::WALLETS].where(owner_id: owner).count).to eq(1)
    expect(db[Ledger::ACCOUNTS].where(owner_type: "wallet", owner_id: ids.first).count).to eq(1)
  end
end
