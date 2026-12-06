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

  it "reconciles against Stripe on an interval and never overlaps two runs" do
    schedule = described_class.definitions(stripe_match_every: 1800).fetch("stripe-match")
    expect(schedule.spec.intervals.map(&:every)).to eq([1800])
    expect(schedule.action.workflow).to eq("StripeMatch")
    expect(schedule.action.task_queue).to eq(Jwallet::Orchestrator::TASK_QUEUE)
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end

  it "releases merchant funds on an interval with the configured settlement delay" do
    schedule = described_class.definitions(fund_releases_every: 1_800, settle_delay_seconds: 86_400).fetch("fund-releases")
    expect(schedule.spec.intervals.map(&:every)).to eq([1_800])
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
    expect(schedule.action.workflow).to eq("FundReleases")
    expect(schedule.action.args).to eq([{ "currency" => "USD", "settle_delay_seconds" => 86_400 }])
  end

  it "sweeps stuck card payments every five minutes by default, never overlapping" do
    schedule = described_class.definitions.fetch("card-payment-sweeper")
    expect(schedule.spec.intervals.map(&:every)).to eq([300])
    expect(schedule.action.workflow).to eq("CardPaymentSweepWorkflow")
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end

  it "sweeps for refund workflows whose start was lost every five minutes by default, never overlapping" do
    schedule = described_class.refund_sweeper(every: 120)
    expect(described_class.definitions.fetch("refund-sweeper").spec.intervals.map(&:every)).to eq([300])
    expect(schedule.spec.intervals.map(&:every)).to eq([120])
    expect(schedule.action.workflow).to eq("RefundSweepWorkflow")
    expect(schedule.action.args).to eq([{ "min_age_seconds" => 300 }])
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end
end
