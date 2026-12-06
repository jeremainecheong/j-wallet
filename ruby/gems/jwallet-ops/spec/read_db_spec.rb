# frozen_string_literal: true

RSpec.describe Jwallet::Ops::ReadDb, :db do
  it "reads the money schemas as ops_reader" do
    expect(ops_db[Sequel[:ledger][:journals]].limit(1).all).to be_an(Array)
    expect(ops_db[Sequel[:cases][:disputes]].limit(1).all).to be_an(Array)
  end

  it "cannot write, even to the schemas it reads" do
    run = recon_run
    expect { ops_db[Sequel[:recon][:exceptions]].insert(run_id: run[:id], kind: "drift", reference: "x") }
      .to raise_error(Sequel::DatabaseError, /read-only|permission|privilege/i)
    expect { ops_db[Sequel[:ledger][:journals]].insert(kind: "x", reference_type: "x", reference_id: uuid) }
      .to raise_error(Sequel::DatabaseError, /read-only|permission|privilege/i)
  end

  it "cannot read idempotency records or the outbox" do
    expect { ops_db[Sequel[:integration][:outbox]].limit(1).all }
      .to raise_error(Sequel::DatabaseError, /permission|privilege/i)
  end
end
