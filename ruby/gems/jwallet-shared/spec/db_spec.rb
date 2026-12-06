# frozen_string_literal: true

require "jwallet/shared/db"

RSpec.describe Jwallet::Shared::Db do
  # A connection double that records statements and can fail on COMMIT.
  let(:conn) do
    Class.new do
      attr_reader :statements
      attr_accessor :commit_failures

      def initialize = (@statements = []; @commit_failures = [])

      def exec(sql)
        @statements << sql
        raise @commit_failures.shift if sql == "COMMIT" && @commit_failures.any?
      end
    end.new
  end

  def pg_error(sqlstate)
    result = instance_double(PG::Result)
    allow(result).to receive(:error_field).with(PG::Result::PG_DIAG_SQLSTATE).and_return(sqlstate)
    PG::Error.new("conflict").tap { |e| allow(e).to receive(:result).and_return(result) }
  end

  it "retries the whole block on a 40001 conflict" do
    conn.commit_failures = [pg_error("40001"), pg_error("40001")]
    runs = 0
    result = described_class.transaction(conn, sleeper: ->(_) {}) { runs += 1; :ok }
    expect(result).to eq(:ok)
    expect(runs).to eq(3)
    expect(conn.statements.count("ROLLBACK")).to eq(2)
  end

  it "does not retry other database errors" do
    conn.commit_failures = [pg_error("23505")]
    runs = 0
    expect { described_class.transaction(conn, sleeper: ->(_) {}) { runs += 1 } }.to raise_error(PG::Error)
    expect(runs).to eq(1)
  end

  it "gives up after max_attempts" do
    conn.commit_failures = Array.new(5) { pg_error("40001") }
    expect { described_class.transaction(conn, max_attempts: 3, sleeper: ->(_) {}) { nil } }
      .to raise_error(described_class::RetriesExhausted)
  end

  it "rolls back and re-raises application errors" do
    expect { described_class.transaction(conn) { raise ArgumentError, "insufficient funds" } }.to raise_error(ArgumentError)
    expect(conn.statements.last).to eq("ROLLBACK")
  end
end
