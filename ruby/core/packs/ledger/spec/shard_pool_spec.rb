# frozen_string_literal: true

RSpec.describe Ledger::ShardPool, :db do
  subject(:pool) { described_class.new(4) }

  # Transactions that never end.
  let(:others) { Array.new(5) { instance_double(Sequel::Database, after_commit: nil, after_rollback: nil) } }

  it "keeps a shard that worked for the next transaction, and draws a new one after a collision" do
    first = db.transaction { pool.take(db) }
    3.times { expect(db.transaction { pool.take(db) }).to eq(first) }

    db.transaction(rollback: :always) { expect(pool.take(db)).to eq(first) }
    expect(Array.new(30) { db.transaction(rollback: :always) { pool.take(db) } }.uniq.size).to be > 1
  end

  it "gives transactions that run side by side different shards while there are any, and still one when there are not" do
    expect(others.first(4).map { pool.take(it) }.sort).to eq([0, 1, 2, 3])
    expect(pool.take(others.last)).to be_between(0, 3)
  end
end
