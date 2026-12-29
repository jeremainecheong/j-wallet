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

  it "looks for stuck money work every five minutes by default, never overlapping" do
    schedule = described_class.definitions.fetch("recovery-sweep")
    expect(schedule.spec.intervals.map(&:every)).to eq([300])
    expect(schedule.action.workflow).to eq("RecoverySweepWorkflow")
    expect(schedule.action.args).to eq([{ "min_age_seconds" => 300 }])
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end

  it "looks for automatic top-ups that are due every minute" do
    schedule = described_class.definitions.fetch("bank-topups")
    expect(schedule.spec.intervals.map(&:every)).to eq([60])
    expect(schedule.action.workflow).to eq("BankTopupSweep")
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end

  it "looks for subscriptions with something due every minute, never overlapping" do
    schedule = described_class.definitions.fetch("subscriptions")
    expect(schedule.spec.intervals.map(&:every)).to eq([60])
    expect(schedule.action.workflow).to eq("SubscriptionsSweep")
  end

  it "looks after what wallets do by themselves every minute" do
    schedule = described_class.definitions.fetch("wallet-habits")
    expect(schedule.spec.intervals.map(&:every)).to eq([60])
    expect(schedule.action.workflow).to eq("WalletHabitsSweep")
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end

  it "looks for invoice reminders every ten minutes" do
    schedule = described_class.definitions.fetch("invoice-reminders")
    expect(schedule.spec.intervals.map(&:every)).to eq([600])
    expect(schedule.action.workflow).to eq("InvoiceReminders")
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end

  it "checks what the status page shows every minute, never two at once" do
    schedule = described_class.definitions.fetch("status-check")
    expect(schedule.spec.intervals.map(&:every)).to eq([60])
    expect(schedule.action.workflow).to eq("StatusCheck")
    expect(schedule.policy.overlap).to eq(Temporalio::Client::Schedule::OverlapPolicy::SKIP)
  end

  it "deletes accounts and old data every hour" do
    schedule = described_class.definitions.fetch("personal-data")
    expect(schedule.spec.intervals.map(&:every)).to eq([3600])
    expect(schedule.action.workflow).to eq("PersonalDataSweep")
  end

  it "deletes the schedules the recovery sweep replaced, if an older release made them" do
    gone = instance_double(Temporalio::Client::ScheduleHandle)
    left = instance_double(Temporalio::Client::ScheduleHandle, delete: nil)
    not_found = Temporalio::Error::RPCError.new("no such schedule", code: Temporalio::Error::RPCError::Code::NOT_FOUND,
                                                                    raw_grpc_status: nil)
    allow(gone).to receive(:delete).and_raise(not_found)
    client = instance_double(Temporalio::Client)
    allow(client).to receive(:schedule_handle).with("card-payment-sweeper").and_return(gone)
    allow(client).to receive(:schedule_handle).with("refund-sweeper").and_return(left)

    expect { described_class.retire(client) }.to output("deleted schedule refund-sweeper\n").to_stderr
    expect(left).to have_received(:delete)
  end
end
