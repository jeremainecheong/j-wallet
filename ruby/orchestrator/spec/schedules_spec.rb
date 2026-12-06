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

  it "releases merchant funds on an interval with the configured settlement delay" do
    schedule = described_class.definitions(fund_releases_every: 1_800, settle_delay_seconds: 86_400).fetch("fund-releases")
    expect(schedule.spec.intervals.map(&:every)).to eq([1_800])
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
    expect(schedule.action.workflow).to eq("FundReleases")
    expect(schedule.action.args).to eq([{ "currency" => "USD", "settle_delay_seconds" => 86_400 }])
  end
end
