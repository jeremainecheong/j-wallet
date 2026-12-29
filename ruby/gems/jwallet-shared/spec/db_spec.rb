# frozen_string_literal: true

require "jwallet/shared/db"

RSpec.describe Jwallet::Shared::Db do
  # A Sequel mock database: no server, but real transaction handling, and it
  # records every statement it would have sent.
  let(:db) { Sequel.mock(host: "postgres") }
  let(:no_sleep) { ->(_) {} }

  def conflict = Sequel::SerializationFailure.new("restart transaction: TransactionRetryWithProtoRefreshError")

  it "retries the whole block on a serialization conflict" do
    runs = 0
    result = described_class.transaction(db, sleeper: no_sleep) do
      runs += 1
      raise conflict if runs < 3

      :ok
    end
    expect(result).to eq(:ok)
    expect(runs).to eq(3)
    expect(db.sqls).to eq(%w[BEGIN ROLLBACK BEGIN ROLLBACK BEGIN COMMIT])
  end

  it "does not retry other database errors" do
    runs = 0
    expect do
      described_class.transaction(db, sleeper: no_sleep) do
        runs += 1
        raise Sequel::UniqueConstraintViolation, "dup"
      end
    end.to raise_error(Sequel::UniqueConstraintViolation)
    expect(runs).to eq(1)
  end

  it "gives up after max_attempts" do
    expect { described_class.transaction(db, max_attempts: 3, sleeper: no_sleep) { raise conflict } }
      .to raise_error(described_class::RetriesExhausted, /3 attempts/)
  end

  it "rolls back and re-raises application errors" do
    expect { described_class.transaction(db) { raise ArgumentError, "insufficient funds" } }.to raise_error(ArgumentError)
    expect(db.sqls.last).to eq("ROLLBACK")
  end

  it "refuses to run inside another transaction, where a retry cannot work" do
    db.transaction do
      expect { described_class.transaction(db) { nil } }.to raise_error(ArgumentError, /outermost/)
    end
  end

  it "backs off exponentially with jitter" do
    expect(described_class.backoff(1, 0.01)).to be_between(0, 0.01)
    expect(described_class.backoff(4, 0.01)).to be_between(0, 0.08)
  end

  it "reads a URL that names several servers" do
    url = "postgresql://core@db-0:26257,db-1:26258,db-2/jwallet?sslmode=disable"
    expect(described_class.servers(url)).to eq(["postgresql://core@db-0:26257/jwallet?sslmode=disable",
                                                { host: "db-0,db-1,db-2", port: "26257,26258,5432" }])
    one = "postgresql://core@db-0:26257/jwallet?options=a,b"
    expect(described_class.servers(one)).to eq([one, {}])
  end
end
