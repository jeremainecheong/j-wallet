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

  it "starts the payout scheduler daily with the configured minimum" do
    schedule = described_class.definitions(payouts_cron: "30 1 * * *", payout_minimum_minor: 500).fetch("daily-payouts")
    expect(schedule.spec.cron_expressions).to eq(["30 1 * * *"])
    expect(schedule.action.workflow).to eq("PayoutScheduleWorkflow")
    expect(schedule.action.args).to eq([{ "currency" => "USD", "minimum_minor" => 500 }])
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end

  it "sweeps for refund workflows whose start was lost every few minutes, without overlap" do
    schedule = described_class.definitions(refund_sweep_every: 120).fetch("refund-sweeper")
    expect(schedule.spec.intervals.map(&:every)).to eq([120])
    expect(schedule.action.workflow).to eq("RefundSweepWorkflow")
    expect(schedule.action.args).to eq([{ "min_age_seconds" => 300 }])
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end
end
