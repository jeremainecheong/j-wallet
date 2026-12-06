# frozen_string_literal: true

# These race real transactions against CockroachDB from many threads. Each
# thread checks out its own connection from the pool, and the pg driver
# releases Ruby's lock while it waits on the database, so the transactions
# genuinely overlap.
RSpec.describe "Concurrent wallet transfers", :db do
  def transfer(from, to, amount, key: SecureRandom.uuid)
    Wallet.transfer(db, actor: "spec", key:, from_wallet_id: from, to_wallet_id: to, amount: usd(amount))
  end

  # Runs the block in n threads released at the same moment; returns each
  # thread's value or the exception it raised.
  def race(threads)
    gate = Queue.new
    workers = Array.new(threads) do |i|
      Thread.new do
        gate.pop
        yield i
      rescue StandardError => e
        e
      end
    end
    threads.times { gate << :go }
    workers.map(&:value)
  end

  it "lets exactly as many spends through as the balance covers" do
    payer = new_wallet(balance: 10_000)
    payees = Array.new(8) { new_wallet }

    results = race(8) { |i| transfer(payer, payees[i], 3_000) }

    succeeded = results.grep(Hash)
    expect(succeeded.size).to eq(3)
    expect(results - succeeded).to all(be_a(Ledger::InsufficientFunds))
    expect(balance_of(payer)).to eq(1_000)
    expect(payees.sum { |payee| balance_of(payee) }).to eq(9_000)
    expect(journal_sums(succeeded.map { |r| r["journal_id"] })).to all(eq(0))
  end

  it "never deadlocks or loses money on transfers in both directions" do
    alice = new_wallet(balance: 5_000)
    bob = new_wallet(balance: 5_000)

    results = race(10) { |i| i.even? ? transfer(alice, bob, 100 + i) : transfer(bob, alice, 100 + i) }

    expect(results).to all(be_a(Hash))
    sent_by_alice = (0...10).select(&:even?).sum { |i| 100 + i }
    sent_by_bob = (0...10).select(&:odd?).sum { |i| 100 + i }
    expect(balance_of(alice)).to eq(5_000 - sent_by_alice + sent_by_bob)
    expect(balance_of(alice) + balance_of(bob)).to eq(10_000)
  end

  it "applies one transfer when the same request arrives many times at once" do
    payer = new_wallet(balance: 10_000)
    payee = new_wallet
    key = SecureRandom.uuid

    results = race(6) { transfer(payer, payee, 2_500, key:) }

    expect(results).to all(be_a(Hash))
    expect(results.map { |r| r["transfer_id"] }.uniq.size).to eq(1)
    expect(balance_of(payee)).to eq(2_500)
    expect(db[Wallet::TRANSFERS].where(from_wallet_id: payer).count).to eq(1)
  end
end
