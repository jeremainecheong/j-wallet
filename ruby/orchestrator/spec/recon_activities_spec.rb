# frozen_string_literal: true

require "jwallet/orchestrator/activities/recon"

RSpec.describe Jwallet::Orchestrator::Activities::Recon, :db do
  let(:db) { Jwallet::Orchestrator.db }
  let(:enqueue) { described_class::Enqueue.new(db:) }
  let(:status) { described_class::Status.new(db:) }

  it "queues a run once per idempotency key" do
    key = "spec:#{SecureRandom.uuid}"
    run_id = enqueue.execute("ledger_integrity", key)
    expect(enqueue.execute("ledger_integrity", key)).to eq(run_id)
    expect(db[described_class::RUNS].where(idempotency_key: key).count).to eq(1)
    expect(status.execute(run_id)).to eq("status" => "QUEUED", "error" => nil, "exceptions" => 0)
  end

  it "reports a finished run with its exception count" do
    run_id = enqueue.execute("ledger_integrity", "spec:#{SecureRandom.uuid}")
    db[described_class::RUNS].where(id: run_id).update(status: "DONE")
    expect(status.execute(run_id)).to include("status" => "DONE", "exceptions" => 0)
  end

  it "counts open exceptions that a later stripe_match run still sees" do
    first = enqueue.execute("stripe_match", "spec:#{SecureRandom.uuid}")
    second = enqueue.execute("stripe_match", "spec:#{SecureRandom.uuid}")
    db[described_class::EXCEPTIONS].insert(run_id: first, last_seen_run_id: second, kind: "missing_internal",
                                           source: "capture", reference: "capture:pi_#{SecureRandom.hex(6)}")
    expect(status.execute(second)["exceptions"]).to eq(1)
  end
end
