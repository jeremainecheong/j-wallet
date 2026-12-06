# frozen_string_literal: true

require "jwallet/orchestrator/schedules"

RSpec.describe Jwallet::Orchestrator::Schedules do
  it "runs the ledger integrity check on an interval and never overlaps two checks" do
    schedule = described_class.definitions(ledger_integrity_every: 900).fetch("ledger-integrity")
    expect(schedule.spec.intervals.map(&:every)).to eq([900])
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
    expect(schedule.action.workflow).to eq("LedgerIntegrity")
    expect(schedule.action.task_queue).to eq(Jwallet::Orchestrator::TASK_QUEUE)
  end
end
