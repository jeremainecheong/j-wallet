# frozen_string_literal: true

require "temporalio/testing"
require_relative "../lib/jwallet/orchestrator/payouts/core_activities"

RSpec.describe Jwallet::Orchestrator::Payouts::CoreActivities do
  let(:v1) { Jwallet::Core::V1 }

  let(:payout) do
    v1::Payout.new(id: "p-1", merchant_id: "m-1", stripe_account_id: "acct_1", status: :PAYOUT_STATUS_PENDING,
                   amount: v1::Money.new(amount_minor: 900, currency: "USD"))
  end
  let(:stub) { instance_double(Jwallet::Core::V1::PayoutsService::Stub) }
  let(:env) { Temporalio::Testing::ActivityEnvironment.new }

  around do |example|
    Jwallet::Orchestrator::Payouts::CoreStub.payouts = stub
    example.run
  ensure
    Jwallet::Orchestrator::Payouts::CoreStub.payouts = nil
  end

  it "creates a payout with the caller's key and returns it as a plain Hash" do
    allow(stub).to receive(:create_payout) do |request|
      expect(request.idempotency.key).to eq("payout-m-1-USD-2026-12-06")
      v1::CreatePayoutResponse.new(payout:)
    end
    input = { "key" => "payout-m-1-USD-2026-12-06", "merchant_id" => "m-1", "currency" => "USD", "minimum_minor" => 100 }
    result = env.run(described_class::Create.new, input)
    expect(result).to include("payout_id" => "p-1", "amount_minor" => 900, "status" => "PENDING", "stripe_account_id" => "acct_1")
  end

  it "returns the skip reason when core pays nothing" do
    allow(stub).to receive(:create_payout).and_return(v1::CreatePayoutResponse.new(skipped_reason: "no connected account"))
    result = env.run(described_class::Create.new,
                     { "key" => "k", "merchant_id" => "m-1", "currency" => "USD", "minimum_minor" => 1 })
    expect(result).to eq("skipped_reason" => "no connected account")
  end

  it "reads a payout to resume" do
    payout.failure_code = "account_closed"
    allow(stub).to receive(:get_payout).with(v1::GetPayoutRequest.new(id: "p-1")).and_return(v1::GetPayoutResponse.new(payout:))
    result = env.run(described_class::Get.new, { "payout_id" => "p-1" })
    expect(result).to include("payout_id" => "p-1", "status" => "PENDING", "failure_code" => "account_closed")
  end

  it "turns an instant payout into a standard one" do
    payout["method"] = :PAYOUT_METHOD_STANDARD
    request = v1::DowngradePayoutRequest.new(payout_id: "p-1", failure_code: "declined", stripe_payout_id: "po_1")
    allow(stub).to receive(:downgrade_payout).with(request).and_return(v1::DowngradePayoutResponse.new(payout:))
    result = env.run(described_class::Downgrade.new,
                     { "payout_id" => "p-1", "failure_code" => "declined", "stripe_payout_id" => "po_1" })
    expect(result).to include("method" => "STANDARD")
  end

  it "makes core's refusals non-retryable and leaves other errors to Temporal's retries" do
    allow(stub).to receive(:mark_payout_paid).and_raise(GRPC::FailedPrecondition.new("payout p-1 is PENDING"))
    expect { env.run(described_class::MarkPaid.new, { "payout_id" => "p-1", "stripe_payout_id" => "po_1" }) }
      .to raise_error(Temporalio::Error::ApplicationError) { |e| expect([e.type, e.non_retryable]).to eq(["CoreRejected", true]) }

    allow(stub).to receive(:release_payout).and_raise(GRPC::Unavailable.new("core is down"))
    expect { env.run(described_class::Release.new, { "payout_id" => "p-1" }) }.to raise_error(GRPC::Unavailable)
  end
end
