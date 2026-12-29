# frozen_string_literal: true

require "securerandom"
require "temporalio/testing"
require "temporalio/worker"
require_relative "../lib/jwallet/orchestrator"
require_relative "../lib/jwallet/orchestrator/payouts"

# Fakes for core and Stripe, registered under the real activity names. Each
# call is recorded so the specs can check exactly what was sent where.
module PayoutFakes
  LOCK = Mutex.new
  CALLS = [] # rubocop:disable Style/MutableConstant
  CONFIG = {} # rubocop:disable Style/MutableConstant

  def self.reset(**config)
    LOCK.synchronize { CALLS.clear }
    CONFIG.replace(config)
  end

  def self.record(call) = LOCK.synchronize { CALLS << call }

  def self.calls = LOCK.synchronize { CALLS.dup }

  def self.fake(name, &)
    Class.new(Temporalio::Activity::Definition) do
      activity_name name
      define_method(:execute) do |input|
        PayoutFakes.record([name, input])
        instance_exec(input, &)
      end
    end
  end

  def self.payout(**fields)
    { "payout_id" => "11111111-1111-4111-8111-111111111111", "merchant_id" => "m-1", "stripe_account_id" => "acct_1",
      "amount_minor" => 4_500, "currency" => "USD", "status" => "PENDING", "stripe_transfer_id" => "", "stripe_payout_id" => "" }
      .merge(fields)
  end

  def self.reject(type, details = {})
    raise Temporalio::Error::ApplicationError.new("refused", details, type:, non_retryable: true)
  end

  CORE = [
    fake("CoreCreatePayout") { |_| CONFIG[:skip] ? { "skipped_reason" => "below the minimum" } : PayoutFakes.payout },
    fake("CoreGetPayout") { |_| PayoutFakes.payout(**CONFIG.fetch(:payout)) },
    fake("CoreRecordPayoutTransfer") do |i|
      PayoutFakes.payout(status: "TRANSFERRED", stripe_transfer_id: i["stripe_transfer_id"])
    end,
    fake("CoreRecordPayoutSent") do |i|
      PayoutFakes.payout(status: "TRANSFERRED", stripe_transfer_id: "tr_1", stripe_payout_id: i["stripe_payout_id"])
    end,
    fake("CoreMarkPayoutPaid") do |i|
      PayoutFakes.payout(status: "PAID", stripe_transfer_id: "tr_1", stripe_payout_id: i["stripe_payout_id"])
    end,
    fake("CoreMarkPayoutFailed") do |_|
      PayoutFakes.payout(status: "FAILED", stripe_transfer_id: "tr_1", stripe_payout_id: "po_1")
    end,
    fake("CoreReleasePayout") { |_| PayoutFakes.payout(status: "RELEASED") },
    fake("CoreListDuePayouts") { |_| CONFIG.fetch(:due) }
  ].freeze

  STRIPE = [
    fake("StripeCreateTransfer") do |_|
      refused = CONFIG[:reject_transfer]
      refused = PayoutFakes.calls.count { |name, _| name == "StripeCreateTransfer" } <= refused if refused.is_a?(Integer)
      refused ? PayoutFakes.reject("StripeInvalidRequest", CONFIG[:reject_details] || {}) : { "id" => "tr_1" }
    end,
    fake("StripeCreatePayout") { |_| { "id" => "po_1", "status" => CONFIG.fetch(:created_status, "pending") } },
    fake("StripeRetrievePayout") { |_| { "id" => "po_1", "status" => CONFIG.fetch(:retrieved_status, "pending") } },
    fake("StripeCreateTransferReversal") { |_| { "id" => "trr_1" } }
  ].freeze
end

RSpec.describe Jwallet::Orchestrator::Payouts::PayoutWorkflow do
  let(:input) { { "merchant_id" => "m-1", "currency" => "USD", "minimum_minor" => 100 } }

  # Runs a core worker and a Stripe worker in the time-skipping test server.
  # The block gets the started workflow handle and returns the result.
  def run_payout(workflow: described_class, args: input, **config)
    PayoutFakes.reset(**config)
    Temporalio::Testing::WorkflowEnvironment.start_time_skipping do |env|
      queue = "test-#{SecureRandom.uuid}"
      core = Temporalio::Worker.new(client: env.client, task_queue: queue, workflows: Jwallet::Orchestrator::Payouts::WORKFLOWS,
                                    activities: PayoutFakes::CORE)
      stripe = Temporalio::Worker.new(client: env.client, task_queue: Jwallet::Orchestrator::STRIPE_TASK_QUEUE,
                                      activities: PayoutFakes::STRIPE)
      Temporalio::Worker.run_all(core, stripe) do
        handle = env.client.start_workflow(workflow, args, id: "wf-#{SecureRandom.uuid}", task_queue: queue)
        yield handle if block_given?
        handle.result
      end
    end
  end

  def called = PayoutFakes.calls.map(&:first)

  def stripe_event(type, **object) = { "type" => type, "object_id" => "po_1", "object" => { "id" => "po_1", **object } }

  it "transfers, pays out and settles on payout.paid evidence" do
    result = run_payout { |h| h.signal("stripe_event", stripe_event("payout.paid")) }

    expect(result).to include("status" => "PAID")
    expect(called).to eq(%w[CoreCreatePayout StripeCreateTransfer CoreRecordPayoutTransfer StripeCreatePayout
                            CoreRecordPayoutSent CoreMarkPayoutPaid])
  end

  it "uses its own workflow id as core's idempotency key and passes it to Stripe as the routing reference" do
    run_payout { |h| h.signal("stripe_event", stripe_event("payout.paid")) }
    calls = PayoutFakes.calls.to_h
    expect(calls["StripeCreateTransfer"]["workflow_id"]).to eq(calls["CoreCreatePayout"]["key"])
    expect(calls["StripeCreateTransfer"]).to include("payout_id" => PayoutFakes.payout["payout_id"], "amount_minor" => 4_500,
                                                     "stripe_account_id" => "acct_1")
  end

  it "releases without a reversal when Stripe refuses the transfer" do
    result = run_payout(reject_transfer: true)

    expect(result).to include("status" => "RELEASED", "reason" => "StripeInvalidRequest",
                              "failure_code" => "stripe_invalid_request")
    expect(called).to eq(%w[CoreCreatePayout StripeCreateTransfer CoreMarkPayoutFailed CoreReleasePayout])
  end

  it "records Stripe's error code when it refuses the transfer" do
    result = run_payout(reject_transfer: true, reject_details: { "code" => "insufficient_capabilities_for_transfer" })

    expect(result).to include("failure_code" => "insufficient_capabilities_for_transfer")
    expect(PayoutFakes.calls.to_h["CoreMarkPayoutFailed"]).to include("failure_code" => "insufficient_capabilities_for_transfer")
  end

  it "waits for the platform's Stripe balance to fill instead of failing the payout" do
    result = run_payout(reject_transfer: 2, reject_details: { "code" => "balance_insufficient" }) do |h|
      h.signal("stripe_event", stripe_event("payout.paid"))
    end

    expect(result).to include("status" => "PAID")
    transfers = PayoutFakes.calls.filter_map { |name, i| i["ask"] if name == "StripeCreateTransfer" }
    expect(transfers).to eq([2, 3])
    expect(called).not_to include("CoreMarkPayoutFailed")
  end

  it "gives the money back when the platform's Stripe balance stays short" do
    result = run_payout(args: input.merge("funds_wait" => 0), reject_transfer: true,
                        reject_details: { "code" => "balance_insufficient" })

    expect(result).to include("status" => "RELEASED", "failure_code" => "balance_insufficient")
  end

  it "marks failed, reverses the transfer and releases on payout.failed" do
    result = run_payout { |h| h.signal("stripe_event", stripe_event("payout.failed", failure_code: "account_closed")) }

    expect(result).to include("status" => "RELEASED", "failure_code" => "account_closed")
    expect(called.last(3)).to eq(%w[CoreMarkPayoutFailed StripeCreateTransferReversal CoreReleasePayout])
  end

  it "asks Stripe on a timer when no webhook arrives, and settles only on its answer" do
    result = run_payout(retrieved_status: "paid")

    expect(result).to include("status" => "PAID")
    expect(called).to include("StripeRetrievePayout")
    expect(called).not_to include("CoreMarkPayoutFailed")
  end

  it "handles a payout that fails after it was paid" do
    result = run_payout do |h|
      h.signal("stripe_event", stripe_event("payout.paid"))
      sleep 0.05 until h.query("state")["status"] == "PAID"
      h.signal("stripe_event", stripe_event("payout.failed", failure_code: "could_not_process"))
    end

    expect(result).to include("status" => "RELEASED", "failure_code" => "could_not_process")
    expect(called).to include("CoreMarkPayoutPaid", "CoreMarkPayoutFailed", "StripeCreateTransferReversal")
  end

  it "ignores events for other objects and never sends a second transfer or payout" do
    run_payout do |h|
      h.signal("stripe_event", { "type" => "payout.failed", "object_id" => "po_other", "object" => {} })
      h.signal("stripe_event", stripe_event("payout.paid"))
    end
    expect(called.count("StripeCreateTransfer")).to eq(1)
    expect(called.count("StripeCreatePayout")).to eq(1)
    expect(called).not_to include("CoreMarkPayoutFailed")
  end

  it "skips when core has nothing to pay" do
    expect(run_payout(skip: true)).to include("status" => "SKIPPED", "reason" => "below the minimum")
    expect(called).to eq(["CoreCreatePayout"])
  end

  # Started with a payout_id, by the recovery sweep or a late payout.failed.
  describe "resuming a payout whose workflow is gone" do
    let(:resume) { { "payout_id" => PayoutFakes.payout["payout_id"] } }

    def resumed(status, **fields) = { args: resume, payout: { status:, **fields } }

    it "sends the transfer that a PENDING payout is still waiting for" do
      result = run_payout(**resumed("PENDING"), created_status: "paid") do |h|
        sleep 0.05 until h.query("state")["status"] == "PAID"
        h.signal("stripe_event", stripe_event("payout.failed", failure_code: "account_closed"))
      end
      expect(result).to include("status" => "RELEASED")
      expect(called.first(4)).to eq(%w[CoreGetPayout StripeCreateTransfer CoreRecordPayoutTransfer StripeCreatePayout])
    end

    it "reads the Stripe payout core already knows and never creates another" do
      result = run_payout(**resumed("TRANSFERRED", stripe_transfer_id: "tr_1", stripe_payout_id: "po_1"),
                          retrieved_status: "canceled")
      expect(result).to include("status" => "RELEASED", "failure_code" => "canceled")
      expect(called).to eq(%w[CoreGetPayout StripeRetrievePayout CoreRecordPayoutSent CoreMarkPayoutFailed
                              StripeCreateTransferReversal CoreReleasePayout])
    end

    it "brings back the money of a FAILED payout" do
      result = run_payout(**resumed("FAILED", stripe_transfer_id: "tr_1", failure_code: "account_closed"))
      expect(result).to include("status" => "RELEASED", "failure_code" => "account_closed")
      expect(called).to eq(%w[CoreGetPayout StripeCreateTransferReversal CoreReleasePayout])
    end

    it "needs no reversal when the transfer never happened" do
      run_payout(**resumed("FAILED", failure_code: "balance_insufficient"))
      expect(called).to eq(%w[CoreGetPayout CoreReleasePayout])
    end

    it "leaves a RELEASED payout alone" do
      expect(run_payout(**resumed("RELEASED"))).to include("status" => "RELEASED")
      expect(called).to eq(["CoreGetPayout"])
    end
  end

  describe Jwallet::Orchestrator::Payouts::PayoutScheduleWorkflow do
    it "starts one payout workflow per due merchant" do
      due = Array.new(2) { SecureRandom.uuid }
      result = run_payout(workflow: described_class, args: { "currency" => "USD" }, skip: true, due:)
      expect(result).to eq("due" => 2, "started" => 2)
    end
  end
end
